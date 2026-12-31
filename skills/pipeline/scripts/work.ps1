# Tells the release watcher what work is coming, so it can put several changes in one release, and hands finished work over.
#
#   work start -Minutes 25 -Summary "Search box on the list" [-Urgency asap|normal|can-wait]
#   work update -Minutes 10              # 10 more minutes from now
#   work level -Level minor|point|major  # only when the owner names the release level; the coordinator otherwise decides
#   work urgency -Urgency asap           # also works after the branch is queued; -Branch <name> for another one
#   work queue [-Replace]                # hand the finished commit over as a tag, and start a fresh branch
#   work finish                          # where nothing integrates for you: the work is done, note how long it took
#   work prerelease [-Replace]           # only when the owner or the plan asks: a private test build of this commit
#   work cancel                          # the work won't be queued after all
#   work list                            # everything registered, and how long recent work really took
#   work release-now                     # the owner wants whatever is queued released without waiting
#   work super [-Off]                    # the owner wants every test there is on the next release, whatever its level
#
# -Minutes is wall-clock time until this branch is queued, tests included, at the speed Claude works. It is not how
# long a person would take. Entries are one JSON file per branch in the main checkout's .pipeline/work, since a worker goes
# on to its next branch while the last one is still queued. The watcher sees the ready/ tag arrive by itself.
param(
    [Parameter(Mandatory, Position = 0)] [ValidateSet('start', 'update', 'urgency', 'level', 'queue', 'finish', 'prerelease', 'cancel', 'list', 'release-now', 'super')] [string]$Action,
    [double]$Minutes,
    [string]$Summary,
    [ValidateSet('asap', 'normal', 'can-wait')] [string]$Urgency,
    [ValidateSet('point', 'minor', 'major')] [string]$Level,   # the release level, only when the owner says so
    [string]$Branch,
    [switch]$Replace,
    [switch]$Off        # with super: take the request back
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')
$Pipe = Get-Pipeline; New-PipelineFolders $Pipe
$root = $Pipe.Root; $dir = $Pipe.Work; $state = $Pipe.State; $remote = $Pipe.Remote; $trunk = $Pipe.Trunk
$integrates = @($Pipe.Settings.parts) -contains 'integrate'
$estimates = Join-Path $state 'estimates.csv'
$now = (Get-Date).ToUniversalTime()

function Read-Entry($f) { Get-Content $f -Raw | ConvertFrom-Json -AsHashtable -DateKind String }
function Save-Entry($f, $e) { $tmp = "$f.tmp"; $e | ConvertTo-Json | Set-Content $tmp -Encoding utf8; Move-Item $tmp $f -Force }
function Show-Recent {
    if (-not (Test-Path $estimates)) { Write-Host 'No finished work recorded yet.'; return }
    Write-Host 'Recent work, estimated -> actual minutes:'
    Import-Csv $estimates | Select-Object -Last 6 | ForEach-Object { Write-Host "  $($_.estimated) -> $($_.actual)  $($_.summary)" }
}

if ($Action -in 'release-now', 'queue', 'prerelease', 'super' -and -not $integrates) {
    Write-Host "NOT DONE: nothing integrates queued work in this project (the integrate part is off). Push the branch the project's usual way, then: work finish"; exit 1
}
if ($Action -eq 'release-now') {
    $now.ToString('o') | Set-Content (Join-Path $state 'release-now')
    Write-Host 'The watcher will take everything queued on its next poll (within a minute), or when the running integration ends.'
    exit 0
}
if ($Action -eq 'super') {
    # The suite reads it, and a super-suite that passed takes it back (tests -Passed).
    . (Join-Path $PSScriptRoot 'suite-map.ps1'); $asked = Get-SuperAsked $Pipe
    if ($Off) { Remove-Item $asked -Force -ErrorAction SilentlyContinue; Write-Host 'The super-suite is no longer asked for.'; exit 0 }
    if (-not @($Pipe.Settings.suite.checks | Where-Object { $_.layer }).Count) { Write-Host 'NOT DONE: this project has no device tests to run (no check in .claude/pipeline.json has a layer).'; exit 1 }
    $now.ToString('o') | Set-Content $asked
    Write-Host 'The next release runs the super-suite, whatever its level, and so does each one after it until it has passed.'
    exit 0
}
if ($Action -eq 'list') {
    foreach ($f in (Get-ChildItem $dir -Filter *.json)) {
        $e = Read-Entry $f.FullName
        $mins = [Math]::Round(($now - [datetimeoffset]::Parse($e.started).UtcDateTime).TotalMinutes)
        Write-Host "$($e.branch)  $($e.state)  $($e.urgency)  started $mins min ago, estimated $($e.estimate) in all  $($e.summary)"
    }
    Show-Recent
    $pre = Join-Path $dir 'prerelease'
    $asked = @(if (Test-Path $pre) { Get-ChildItem $pre -Filter *.json })
    if ($asked.Count) {
        Write-Host 'Pre-releases asked for (never public; the watcher builds them when no release is due):'
        foreach ($f in $asked) { $p = Read-Entry $f.FullName; Write-Host "  $($p.branch) at $($p.sha.Substring(0, 7))  $($p.summary)" }
    }
    exit 0
}

$top = (git rev-parse --show-toplevel).Trim()
$current = "$(git branch --show-current)".Trim()
$safe = { param($s) Get-SafeName $s }
# This branch's entry, or the one of a branch that was renamed to it. Urgency may also come after queueing, when the
# worktree is on its next branch: then it's the latest entry of this worktree.
$mine = @(Get-ChildItem $dir -Filter *.json | ForEach-Object { @{ File = $_.FullName; E = Read-Entry $_.FullName } } | Where-Object { $_.E.worktree -eq $top } | Sort-Object { [datetimeoffset]::Parse($_.E.started) } -Descending)
$hit = $mine | Where-Object { $_.E.branch -eq $current } | Select-Object -First 1
if (-not $hit) { $hit = $mine | Where-Object { $_.E.state -eq 'working' -and -not (git rev-parse --verify --quiet "refs/heads/$($_.E.branch)") } | Select-Object -First 1 }
if (-not $hit -and $Action -in 'urgency', 'level') { $hit = $mine | Select-Object -First 1 }
$file = if ($hit) { $hit.File } else { Join-Path $dir "$(& $safe (Split-Path $top -Leaf))--$(& $safe $current).json" }
if ($Branch) {
    $file = Get-ChildItem $dir -Filter *.json | Where-Object { (Read-Entry $_.FullName).branch -eq $Branch } | Select-Object -First 1 -ExpandProperty FullName
    if (-not $file) { Write-Error "Nothing is registered for $Branch. See: work list" }
} elseif ((Get-NormalPath $top) -eq (Get-NormalPath $root)) {
    # The main checkout is the coordinator's: work registered from there would have no session of its own to wait for.
    Write-Error 'Run this in a worktree of its own, not the main checkout, or name the work with -Branch.'
}

$badName = "the watcher takes only branch names of letters, digits and . _ / + -, so it would never see '$current'. Rename it: git branch -m $((($current -replace '[^A-Za-z0-9._/+-]+', '-').Trim('-', '.', '/')))"
if ($Action -eq 'queue') {
    trap { Write-Host "NOT QUEUED: $($_.Exception.Message)"; exit 1 }
    function Invoke-Git { $out = @(git @args 2>&1 | ForEach-Object { "$_" }); if ($LASTEXITCODE -ne 0) { throw "git $($args -join ' ') failed: $($out -join ' ')" }; $out }
    if ($Branch) { throw 'queue hands over the branch you are on: leave out -Branch.' }
    if (-not $current -or $current -eq $trunk) { throw 'Not on a feature branch.' }
    if (-not (Test-BranchName $current)) { throw $badName }
    $dirty = @(Invoke-Git status --porcelain)
    if ($dirty.Count) { throw "Commit or remove these first, or they won't be in the release: $(($dirty | Select-Object -First 8) -join '; ')" }
    if (Test-Path (Join-Path $top 'INTEGRATION_FAILURE.md')) { throw 'INTEGRATION_FAILURE.md is still here. Fix the cause, git rm it, and commit.' }
    $null = Invoke-Git fetch --no-tags $remote "+refs/heads/${trunk}:refs/remotes/$remote/$trunk"
    if ([int]@(Invoke-Git rev-list --count "$remote/$trunk..HEAD")[0] -eq 0) { throw "This branch has no commits that $trunk lacks." }
    $sha = @(Invoke-Git rev-parse HEAD)[0]; $tag = "refs/tags/ready/$current"
    # What's already queued for this branch: a tag, or a ready/ branch from before tags were used.
    $there = @(Invoke-Git ls-remote $remote $tag "refs/heads/ready/$current" | Where-Object { $_ } | ForEach-Object { $s, $r = $_ -split '\s+'; @{ Sha = $s; Ref = $r } })
    $old = $there | Where-Object { $_.Ref -eq $tag }
    if (($there | Where-Object { $_.Sha -ne $sha }) -and -not $Replace) { throw "An earlier commit of $current is already queued ($($there[0].Sha.Substring(0, 7))). To queue this one instead, add -Replace." }
    # Who to tell about the outcome, once this worktree is on its next branch. Before the tag, so the watcher finds it.
    $sent = Join-Path $dir 'sent'; New-Item -ItemType Directory -Force $sent | Out-Null
    Save-Entry (Join-Path $sent "$(& $safe $current).json") ([ordered]@{ branch = $current; sha = $sha; worktree = $top; at = $now.ToString('o') })
    $null = Invoke-Git push --force-with-lease --force-if-includes -u $remote "HEAD:refs/heads/$current"
    if (-not $old) { $null = Invoke-Git push $remote "${sha}:$tag" }
    elseif ($old.Sha -ne $sha) { $null = Invoke-Git push "--force-with-lease=${tag}:$($old.Sha)" $remote "${sha}:$tag" }
    foreach ($o in ($there | Where-Object { $_.Ref -ne $tag })) { $null = Invoke-Git push "--force-with-lease=$($o.Ref):$($o.Sha)" $remote ":$($o.Ref)" }
    Write-Host "Queued $current at $($sha.Substring(0, 7)) as the tag ready/$current. Later commits on the branch are not part of it."
    if ((Split-Path $top -Leaf) -like 'fix-*') { exit 0 }   # the watcher's one-off fixer has no next change
    # A name never used before: the history and the reverts on main go by branch name.
    $history = $Pipe.History
    $used = @(Invoke-Git for-each-ref '--format=%(refname)' refs/heads "refs/remotes/$remote") + @(Invoke-Git ls-remote --heads $remote) + @(if (Test-Path $history) { Get-Content $history })
    $base = $current -replace '-n\d+$', ''; $n = 2
    while ($used -match "$([regex]::Escape("$base-n$n"))(\s|$)") { $n++ }
    try { $null = Invoke-Git switch --no-track -c "$base-n$n" "$remote/$trunk" } catch { Write-Host "It is queued, but this worktree couldn't move to a fresh branch: $($_.Exception.Message)"; exit 0 }
    Write-Host "This worktree is now on $base-n$n, a fresh branch from $trunk ($(@(Invoke-Git rev-parse --short HEAD)[0])), ready for the next change."
    exit 0
}
# --- prerelease ---
# A private test build of this exact commit: the watcher builds it and keeps it beside the releases, never named like one.
# It never replaces queue, and this worktree stays on its branch. Only when the owner or the plan asks for one.
if ($Action -eq 'prerelease') {
    trap { Write-Host "NOT ASKED: $($_.Exception.Message)"; exit 1 }
    function Invoke-Git { $out = @(git @args 2>&1 | ForEach-Object { "$_" }); if ($LASTEXITCODE -ne 0) { throw "git $($args -join ' ') failed: $($out -join ' ')" }; $out }
    if (-not $Pipe.Settings.prerelease.enabled) { throw 'pre-releases are off in this project (prerelease.enabled in .claude/pipeline.json).' }
    if ($Branch) { throw 'prerelease builds the branch you are on: leave out -Branch.' }
    if (-not $current -or $current -eq $trunk) { throw 'Not on a feature branch.' }
    if (-not (Test-BranchName $current)) { throw $badName }
    $dirty = @(Invoke-Git status --porcelain)
    if ($dirty.Count) { throw "Commit or remove these first, or they won't be in the build: $(($dirty | Select-Object -First 8) -join '; ')" }
    # The trunk always goes in first, so the feature is tried on the latest release. A merge, not a rebase: the branch is
    # pushed, and the rebase before queueing flattens it later.
    . (Join-Path $PSScriptRoot 'prerelease-plan.ps1')
    $null = Invoke-Git fetch $remote $trunk
    $merge = Merge-PrereleaseBase $top "$remote/$trunk" "Merge $remote/$trunk into $current for a pre-release"
    if ($merge.State -eq 'conflict') {
        throw "$trunk doesn't merge in cleanly (conflicts in $($merge.Files -join ', ')). Run git merge $remote/$trunk, resolve it, commit, test, then work prerelease again."
    }
    if ($merge.State -eq 'merged') {
        Write-Host "Merged $remote/$trunk into $current ($($merge.Sha.Substring(0, 7))). Running the tests on it..."
        & (Get-Process -Id $PID).Path -NoProfile -File (Join-Path $PSScriptRoot 'test.ps1') | Write-Host
        if ($LASTEXITCODE -ne 0) { throw "$trunk is merged in ($($merge.Sha.Substring(0, 7)), not pushed), but the tests fail: fix them, commit, then work prerelease again." }
    }
    $sha = @(Invoke-Git rev-parse HEAD)[0]; $tag = "refs/tags/prerelease/$current"
    $old = @(Invoke-Git ls-remote $remote $tag | Where-Object { $_ } | ForEach-Object { ($_ -split '\s+')[0] }) | Select-Object -First 1
    if ($old -and $old -ne $sha -and -not $Replace) { throw "A pre-release of an earlier commit of $current is already asked for ($($old.Substring(0, 7))). To build this one instead, add -Replace." }
    # Who to tell, saved before the tag so the watcher finds it.
    $pre = Join-Path $dir 'prerelease'; New-Item -ItemType Directory -Force $pre | Out-Null
    $title = if ($hit) { $hit.E.summary } else { '' }
    Save-Entry (Join-Path $pre "$(& $safe $current).json") ([ordered]@{ branch = $current; sha = $sha; worktree = $top; at = $now.ToString('o'); summary = $title })
    $null = Invoke-Git push --force-with-lease --force-if-includes -u $remote "HEAD:refs/heads/$current"
    if (-not $old) { $null = Invoke-Git push $remote "${sha}:$tag" }
    elseif ($old -ne $sha) { $null = Invoke-Git push "--force-with-lease=${tag}:$old" $remote "${sha}:$tag" }
    Write-Host "Asked for a pre-release of $current at $($sha.Substring(0, 7)) (tag prerelease/$current), with $trunk merged in. It is never public."
    Write-Host 'The watcher builds it when no release is due and reports back here. This is not queue: queue the branch as usual when it is done.'
    exit 0
}
# --- end prerelease ---
if ($Action -in 'start', 'update') {
    if ($Minutes -lt 1 -or $Minutes -gt 240) {
        Show-Recent
        Write-Error "-Minutes must be 1 to 240: wall-clock minutes until you queue this, at the speed you work, not a person's. Longer work should be queued in smaller pieces."
    }
}
if ($Summary -and @($Summary.Trim() -split '\s+').Count -gt 8) { Write-Error "-Summary is a title: 5 to 7 words, 8 at most. This has $(@($Summary.Trim() -split '\s+').Count)." }
if ($Action -eq 'start') {
    if (-not $Summary) { Write-Error '-Summary is needed: a title of 5 to 7 words.' }
    $e = [ordered]@{ branch = $current; worktree = $top; summary = $Summary; state = 'working'
        urgency = $(if ($Urgency) { $Urgency } else { 'normal' }); started = $now.ToString('o'); estimate = $Minutes; first = $Minutes }
    Save-Entry $file $e
    Write-Host "Registered: $Minutes min, $($e.urgency)."; Show-Recent; exit 0
}
if (-not (Test-Path $file)) { Write-Error 'Nothing is registered for this worktree. Use: work start -Minutes <n> -Summary "<what>"' }
if ($Action -eq 'cancel') { Remove-Item $file; Write-Host 'Cancelled.'; exit 0 }
$e = Read-Entry $file
if ($Action -eq 'finish') {
    # With a watcher, the queued commit's arrival is the finish, and it writes this line itself.
    if ($integrates) { Write-Error 'Queue it instead (work queue): the watcher notes the time when it arrives.' }
    $actual = [Math]::Max(1, [Math]::Round(($now - [datetimeoffset]::Parse($e.started).UtcDateTime).TotalMinutes, 1))
    [pscustomobject]@{ finished = $now.ToString('o'); branch = $e.branch; estimated = $e.first; actual = $actual; summary = $e.summary } | Export-Csv $estimates -Append
    Remove-Item $file; Write-Host "Finished: $($e.branch), $actual min (estimated $($e.first))."; exit 0
}
if ($Action -eq 'update') {
    # "estimate" is the total from the start, so the watcher's arithmetic stays the same. "first" keeps the original.
    $e.estimate = [Math]::Round(($now - [datetimeoffset]::Parse($e.started).UtcDateTime).TotalMinutes + $Minutes, 1)
    if ($Summary) { $e.summary = $Summary }
}
if ($Action -eq 'urgency' -and -not $Urgency) { Write-Error '-Urgency is needed: asap, normal or can-wait.' }
if ($Action -eq 'level' -and -not $Level) { Write-Error '-Level is needed: point, minor or major.' }
if ($Urgency) { $e.urgency = $Urgency }
if ($Level) { $e.level = $Level }
Save-Entry $file $e
Write-Host "Updated: $($e.branch), $($e.urgency), $($e.estimate) min in all$(if ($e.level) { ", release level $($e.level)" })."
