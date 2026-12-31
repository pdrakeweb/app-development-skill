# Release watcher: polls the remote for ready/* tags and runs the Release Coordinator (the integrate skill) headless, one
# integration at a time. Run it with "watch"; autostart makes a task that does so at sign-in.
#
#   watch            run until stopped
#   watch -Once      one poll (and at most one integration), then exit
#
# - One watcher per project (a named mutex), one integration at a time (.pipeline/integrate.lock, held open with an
#   exclusive OS lock, so it frees itself if the process dies). Another project's watcher has its own of both.
# - Runs at BelowNormal priority, which its checks and Claude inherit: people use this computer too. That is level with test
#   devices, so a check that only builds says "priority": "idle" and runs below them.
# - Several queued branches go into one release. Workers register what's coming and when (work), and release-plan.ps1 weighs
#   holding the queue for it against starting now, using how long runs really take. A batch that fails is undone and tested
#   again in halves, down to one branch.
# - If the same commit is still queued after watcher.attempts runs (Claude crashed, or stopped on "infra"), it's left out
#   until the worker pushes a new commit, so a stuck branch can't burn tokens in a loop or block the others. A run whose tests
#   got too little of this computer doesn't count, three times at most, and the next waits for a calmer one (busy.ps1).
# - Off until the project turns them on: releases (release.enabled), uploads to Google Drive (drive.enabled) and
#   pre-releases (prerelease.enabled).
# Logs: .pipeline/logs/watcher.log, one claude-<time>.log per run, and integration-history.md.
param([switch]$Once)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')
$Pipe = Get-Pipeline; New-PipelineFolders $Pipe
$root = $Pipe.Root; $logs = $Pipe.Logs; $state = $Pipe.State; $remote = $Pipe.Remote; $trunk = $Pipe.Trunk; $main = $Pipe.Main
Set-Location $root
$Watch = $Pipe.Settings.watcher; $PollSeconds = [Math]::Max(1, [int]$Watch.poll); $MaxAttempts = [int]$Watch.attempts
$watchLog = Join-Path $logs 'watcher.log'
$attemptsFile = Join-Path $state 'attempts.json'
$lockPath = $Pipe.Lock
function Log([string]$m) { "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') $m" | Add-Content $watchLog; Write-Host $m }

$mutex = [Threading.Mutex]::new($false, $Pipe.WatcherMutex)
try { $first = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $first = $true }   # the last one was killed: it's ours now
if (-not $first) { Write-Host "$($Pipe.Name)'s release watcher is already running."; exit 0 }

try { (Get-Process -Id $PID).PriorityClass = 'BelowNormal' } catch {}
$claude = if ($Watch.claude) { $Watch.claude } else { (Get-Command claude -ErrorAction SilentlyContinue).Source }
if (-not $claude) { Log 'FATAL: claude is not on PATH.'; exit 1 }
# How stop-services.ps1 finds this process and asks it to end. The start time tells it from a later one with the same id.
$pidFile = Join-Path $state 'watcher.json'; $stopFile = Join-Path $state 'stop-watcher'; $againFile = Join-Path $state 'watcher-again'
Remove-Item $stopFile -ErrorAction SilentlyContinue
Save-Json $pidFile @{ pid = $PID; started = (Get-Process -Id $PID).StartTime.ToUniversalTime().ToString('o') }
# After the note above: whoever stops the watcher sees one of the two all the time.
Remove-Item $againFile -ErrorAction SilentlyContinue
# Long-lived sign-in for headless runs: the token from `claude setup-token`, encrypted with Windows DPAPI so only this
# Windows account can read it. Only the watcher's own claude runs get it; other sessions keep the normal sign-in.
$tokenFile = $Pipe.TokenFile
$auth = if (Test-Path $tokenFile) { 'setup token' } else { 'normal sign-in (no token file; it can expire)' }
Log "Watcher started for $($Pipe.Name) (pid $PID, claude at $claude, poll ${PollSeconds}s, auth: $auth, releases $(if ($Pipe.Settings.release.enabled) { 'on' } else { 'off' }), scripts in $($Pipe.Home))."
$launcher = 'pwsh -NoProfile -File .claude/pipeline.ps1'


# What's queued, oldest first, as @{ Ref = 'ready/x'; Sha = '...' }. A worker queues a commit by tagging it ready/<branch>
# (work queue). A branch of that name counts too; the tag wins.
function Get-Queue {
    $ErrorActionPreference = 'Continue'
    git fetch $remote --prune --no-tags --quiet "+refs/heads/${trunk}:refs/remotes/$remote/$trunk" "+refs/heads/ready/*:refs/remotes/$remote/ready/*" '+refs/tags/ready/*:refs/app-pipeline/ready/*' 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "git fetch failed (exit $LASTEXITCODE)" }
    # Releases tagged elsewhere, so their versions aren't used again. On its own: --prune would delete tags the remote lacks. It
    # refuses a tag that differs here, and the rest still arrive.
    git fetch $remote --no-tags --quiet 'refs/tags/v*:refs/tags/v*' 2>&1 | Out-Null
    Select-Queued @(git for-each-ref --sort=committerdate --format='%(objectname) %(refname)' "refs/remotes/$remote/ready/" refs/app-pipeline/ready/)
}
$script:oddNames = @{}
# Whether the watcher takes this name. One it doesn't is logged once, and never reaches a command line or a prompt.
function Test-TakenName([string]$branch, [string]$ref) {
    if (Test-BranchName $branch) { return $true }
    if (-not $script:oddNames[$ref]) { $script:oddNames[$ref] = $true; Log "IGNORED: '$ref' has characters a branch name may not have here." }
    $false
}
function Select-Queued($lines) {
    $all = @($lines | Where-Object { $_ -and $_ -notmatch '\^\{\}$' } | ForEach-Object { $s, $r = $_ -split '\s+'; @{ Ref = $r -replace "^refs/(remotes/$([regex]::Escape($remote))|app-pipeline|heads|tags)/", ''; Sha = $s; Tag = $r -match '^refs/(app-pipeline|tags)/' } })
    $tagged = @($all | Where-Object { $_.Tag } | ForEach-Object { $_.Ref })
    @($all | Where-Object { ($_.Tag -or $tagged -notcontains $_.Ref) -and (Test-TakenName ($_.Ref -replace '^ready/', '') $_.Ref) })
}
# The same, without touching local refs: used while /integrate runs git in this checkout.
function Get-RemoteQueue {
    $ErrorActionPreference = 'Continue'
    $out = @(git ls-remote $remote 'refs/heads/ready/*' 'refs/tags/ready/*' 2>$null)
    if ($LASTEXITCODE -ne 0) { throw "git ls-remote failed (exit $LASTEXITCODE)" }
    Select-Queued $out
}
function Get-Attempts { if (Test-Path $attemptsFile) { Get-Content $attemptsFile -Raw | ConvertFrom-Json -AsHashtable } else { @{} } }

# When the coordinator rejects a branch (outcome "reverted" or "rejected (conflict)"), someone must fix it. If a live
# Claude session is still working in the branch's worktree, that worker owns the fix: leave it alone (two agents in
# one worktree collide). If not (it was archived or closed), start a headless fixer session in a worktree on the
# branch. It is a Feature Worker (the project's CLAUDE.md): it reads INTEGRATION_FAILURE.md, fixes, tests and queues again, or
# leaves notes and stops. At most $MaxFixes automatic fixes per branch, so a stubborn failure can't loop on tokens.
$MaxFixes = [int]$Watch.fixers
$fixersFile = Join-Path $state 'fixers.json'

. (Join-Path $PSScriptRoot 'sessions.ps1')

# Short headless run that only delivers something: a message to a session, or a push notification to the owner.
# Returns $true if Claude replied SENT.
function Invoke-Delivery([string]$tag, [string]$prompt, [string]$tools) {
    $runLog = Join-Path $logs "notify-$tag-$(Get-Date -Format 'yyyyMMdd-HHmmss').log"
    $ErrorActionPreference = 'Continue'
    if (Test-Path $tokenFile) {
        $sec = (Get-Content $tokenFile -Raw).Trim() | ConvertTo-SecureString
        $env:CLAUDE_CODE_OAUTH_TOKEN = [Net.NetworkCredential]::new('', $sec).Password
    }
    try {
        & $claude -p $prompt --model $Watch.messenger --allowedTools $tools *>&1 | ForEach-Object { "$_" } | Set-Content $runLog
    } finally { Remove-Item Env:CLAUDE_CODE_OAUTH_TOKEN -ErrorAction SilentlyContinue; $ErrorActionPreference = 'Stop' }
    $ok = [bool](Select-String -Path $runLog -Pattern '^SENT\b' -Quiet)
    if (-not $ok) { Log "NOTIFY FAILED ($tag): $((Get-Content $runLog -Tail 2) -join ' | '). Log $runLog." }
    $ok
}
function Send-SessionMessage([string]$name, [string]$text) {
    $prompt = "Deliver one message, then reply with exactly one line: SENT, or FAILED <one-line reason>.`n" +
        "Use SendMessage to send the text between the markers, verbatim and once, to the session named exactly " +
        "'$name'. Use ListAgents first if you need its exact name. Do nothing else.`n" +
        "<<<MESSAGE`n$text`nMESSAGE>>>"
    Invoke-Delivery 'session' $prompt 'ToolSearch,ListAgents,SendMessage'
}
# Headless runs can't push to the phone (no Remote Control), so the push goes through an open desktop session at the
# repo root (the Release Coordinator's), which sends it with PushNotification.
function Send-OwnerPush([string]$text) {
    $relay = Get-LiveSession $root -Exact -InteractiveOnly
    if (-not ($relay -and $relay.Name)) { Log "NOTIFY: no desktop session open at the repo root to push from. Unsent: $text"; return $false }
    $msg = "$($Pipe.Tag) No worker session is open for this branch. Follow 'Push relay' in CLAUDE.md: " +
        "send the owner this push notification with PushNotification, verbatim, then carry on: $text"
    Send-SessionMessage $relay.Name $msg
}

# After an integration: tell the branch's worker session the outcome, so it can report to the owner (released,
# merged) or fix and requeue (reverted, rejected). With no live worker, the owner gets a push from here, and a
# failed branch gets an automatic fixer.
function Send-OutcomeNotices([string]$branch, [string]$readySha, [string]$worktree, $last) {
    $outcome = $last.Outcome; $detail = $last.Detail; $short = $readySha.Substring(0, 7)
    $done = $outcome -match '^(released|merged)'
    $failed = $outcome -match '^(reverted|rejected)'
    if (-not ($done -or $failed)) { return }
    $drive = ''
    if ($driveOn -and $outcome -match '^released v(\S+)') {
        $ver = $Matches[1]
        try { Sync-DriveBuilds } catch { Log "DRIVE: error: $($_.Exception.Message)" }
        $waiting = @(Get-DriveUploads | Where-Object { $_.Version -eq $ver -and -not (Test-Uploaded $_.File.Name) })
        $drive = if (-not $waiting.Count) { " Its files are in $($Pipe.Settings.drive.label)." }
                 else { " Its files aren't in $($Pipe.Settings.drive.label) yet (the upload failed; the watcher retries hourly)." }
    }
    $session = Get-LiveSession $worktree
    if ($session -and $session.Name) {
        $what = if ($done) {
            "That change is done. Follow 'When the release watcher reports back' in CLAUDE.md: check it with git, " +
            "send the owner a push notification and tell them here. Then carry on with your next change, if you have one."
        } else {
            "INTEGRATION_FAILURE.md is on $remote/$branch. Follow 'When the release watcher reports back' in CLAUDE.md: " +
            "commit what you're doing now, switch to $branch, pull the report, fix the cause and queue again."
        }
        $msg = "$($Pipe.Tag) $branch (ready $short): $outcome. $detail.$drive $what"
        if (Send-SessionMessage $session.Name $msg) { Log "NOTIFY: told session '$($session.Name)' (pid $($session.Pid)): $branch $outcome."; return }
    }
    # No live worker (or the message failed): the owner hears it from here.
    if ($done) {
        $push = "$($Pipe.Name): $branch $outcome.$drive"
        if (Send-OwnerPush $push) { Log "NOTIFY: asked the root session to push to the owner: $push" }
    } else {
        try { Start-Fixer $branch $outcome } catch { Log "FIXER: failed to start for ${branch}: $($_.Exception.Message)" }
    }
}
# The files a build needs that git doesn't have (worktrees.copy): Claude Code copies them into worktrees it makes itself.
function Copy-LocalFiles([string]$to) {
    foreach ($f in @($Pipe.Settings.worktrees.copy | Where-Object { $_ })) {
        $from = Join-Path $root $f; $there = Join-Path $to $f
        if (Test-Path $from -PathType Leaf) { New-Item -ItemType Directory -Force (Split-Path $there) | Out-Null; Copy-Item $from $there }
    }
}
function Start-Fixer([string]$branch, [string]$outcome) {
    $fixers = if (Test-Path $fixersFile) { Get-Content $fixersFile -Raw | ConvertFrom-Json -AsHashtable } else { @{} }
    $n = [int]($fixers[$branch] ?? 0)
    if ($MaxFixes -lt 1) { Log "FIXER: off here (watcher.fixers). $branch was ${outcome}: read INTEGRATION_FAILURE.md on it."; return }
    if ($n -ge $MaxFixes) { Log "FIXER: $branch was $outcome again after $n automatic fixes. Leaving it for you: read INTEGRATION_FAILURE.md on the branch."; return }
    $ErrorActionPreference = 'Continue'
    git fetch $remote --quiet "+refs/heads/${branch}:refs/remotes/$remote/$branch" 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) { Log "FIXER: couldn't fetch $branch, so its failure report isn't here; leaving it for you."; return }
    $wt = Get-BranchWorktree $branch
    if ($wt -and (Test-LiveSessionIn $wt)) { Log "FIXER: not needed for $branch; a live session is working in $wt."; return }
    if (-not $wt) {
        $wt = Join-Path $root "$($Pipe.Settings.worktrees.dir)/fix-$(Get-SafeName $branch)"
        if (-not (git rev-parse --verify --quiet "refs/heads/$branch")) { git branch $branch "$remote/$branch" 2>&1 | Out-Null }
        git worktree add $wt $branch 2>&1 | ForEach-Object { "$_" } | Add-Content $watchLog
        if (-not (Test-Path $wt)) { Log "FIXER: couldn't create a worktree for $branch; leaving it for you."; return }
        Copy-LocalFiles $wt
    }
    # Pick up the INTEGRATION_FAILURE.md commit, in a new worktree too: the local branch can be behind the remote. Never
    # reset it: it may hold work that was never pushed.
    $ff = @(git -C $wt merge --ff-only "refs/remotes/$remote/$branch" 2>&1 | ForEach-Object { "$_" } | Where-Object { $_ -notmatch '^hint:' })
    if ($LASTEXITCODE -ne 0) { Log "FIXER: can't bring $wt up to $remote/$branch without losing local work ($($ff -join ' ')). Leaving it for you."; return }
    $ErrorActionPreference = 'Stop'
    if (-not (Test-Path (Join-Path $wt 'INTEGRATION_FAILURE.md'))) { Log "FIXER: no INTEGRATION_FAILURE.md in $wt; not starting one."; return }
    $fixers[$branch] = $n + 1; $fixers | ConvertTo-Json | Set-Content $fixersFile
    $prompt = "You are a Feature Worker (CLAUDE.md, 'Your role'), started automatically because the Release Coordinator " +
        "rejected branch $branch and its original session is gone. Read INTEGRATION_FAILURE.md, find and fix the cause, " +
        "and run the tests. Then follow 'If INTEGRATION_FAILURE.md is on your branch' in CLAUDE.md: remove the report, " +
        "commit, and queue the branch again ($launcher work queue). If you can't fix it with confidence (the intent is unclear, or the fix " +
        "would change behaviour the feature didn't ask for), don't queue: add a 'Fixer notes' section to " +
        "INTEGRATION_FAILURE.md saying what blocks you, commit and push the branch, and stop. Automatic fix $($n + 1) of $MaxFixes."
    $fixLog = Join-Path $logs "fixer-$(Get-SafeName $branch)-$(Get-Date -Format 'yyyyMMdd-HHmmss').log"
    $promptFile = "$fixLog.prompt.txt"; $prompt | Set-Content $promptFile
    # Detached and windowless (conhost --headless): a fix can take a long time and must not block the queue.
    $q = { param($path) "'$("$path".Replace("'", "''"))'" }   # a folder may have an apostrophe in its name
    $cmd = "Set-Location -LiteralPath $(& $q $wt); & $(& $q $claude) -p (Get-Content -Raw -LiteralPath $(& $q $promptFile)) --permission-mode auto *>&1 | ForEach-Object { `"`$_`" } | Set-Content -LiteralPath $(& $q $fixLog)"
    $enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($cmd))
    if (Test-Path $tokenFile) {
        $sec = (Get-Content $tokenFile -Raw).Trim() | ConvertTo-SecureString
        $env:CLAUDE_CODE_OAUTH_TOKEN = [Net.NetworkCredential]::new('', $sec).Password
    }
    try {
        $p = Start-Process (Join-Path $env:windir 'System32\conhost.exe') -WorkingDirectory $wt -PassThru `
            -ArgumentList '--headless', "`"$((Get-Command pwsh).Source)`"", '-NoProfile', '-NonInteractive', '-EncodedCommand', $enc
        Log "FIXER: started for $branch ($outcome), fix $($n + 1) of $MaxFixes, in $wt (pid $($p.Id)), log $fixLog."
    } finally { Remove-Item Env:CLAUDE_CODE_OAUTH_TOKEN -ErrorAction SilentlyContinue }
}
# The history lines, oldest first, as @{ When; Branch; Outcome; Detail }. The coordinator adds one per branch in a batch.
function Get-History {
    $h = $Pipe.History
    if (-not (Test-Path $h)) { return }
    foreach ($l in (Get-Content $h)) {
        $p = $l -split '\s*\|\s*'
        if ($l -notmatch '^\d{4}-\d\d-\d\d' -or $p.Count -lt 3) { continue }
        @{ When = ($p[0].Trim() -replace ' ', 'T'); Branch = $p[1].Trim(); Outcome = $p[2].Trim()
            Detail = $(if ($p.Count -gt 3) { ($p[3..($p.Count - 1)] -join ' | ').Trim() } else { '' }) }
    }
}

. (Join-Path $PSScriptRoot '../../app-development/scripts/release-plan.ps1')
. (Join-Path $PSScriptRoot 'prerelease-plan.ps1')
. (Join-Path $PSScriptRoot 'drive-api.ps1')
. (Join-Path $PSScriptRoot 'drive-connector.ps1')
. (Join-Path $PSScriptRoot 'run-bounded.ps1')
. (Join-Path $PSScriptRoot 'prerelease-lane.ps1')
$workDir = $Pipe.Work
$runsFile = Join-Path $state 'run-times.csv'            # every integration's full run time; kept across restarts
$estimatesFile = Join-Path $state 'estimates.csv'       # workers' estimates against what it really took
$seenFile = Join-Path $state 'queue-seen.json'          # when each ready commit was first seen
$soloFile = Join-Path $state 'solo.json'                # commits whose batch failed -> the largest group to retry them in
$titlesFile = Join-Path $state 'titles.json'            # "<when>|<branch>" of a history line -> short title
$pinsFile = Join-Path $state 'release-pins.json'          # branch -> its release's place in line, put there on the dashboard
$pinRequests = Join-Path $state 'pin-requests'            # what the dashboard asks, one file each, until the watcher reads it
$null = New-Item -ItemType Directory -Force $pinRequests
$releaseNowFile = Join-Path $state 'release-now'
$busyFile = Join-Path $state 'busy.json'                # the last run's tests got too little of this computer
$busyTriesFile = Join-Path $state 'busy-tries.json'     # ready commit -> how many such runs it has had
. (Join-Path $PSScriptRoot 'busy.ps1'); . (Join-Path $PSScriptRoot 'suite-map.ps1'); . (Join-Path $PSScriptRoot 'restore-trunk.ps1')
$runFile = Join-Path $state 'run.json'                  # the coordinator that runs: there afterwards only if it wasn't cleaned up after
$RunLimit = [double]$Watch.runMinutes

# Past releases for the time estimates (Get-RunModel, Get-RunLength), with when each step of the suite ended.
function Get-PastRuns {
    if (-not (Test-Path $runsFile)) { return }
    Import-Csv $runsFile | Where-Object kind -eq 'release' | Select-Object -Last 20 | ForEach-Object {
        $steps = @{}; foreach ($s in ("$($_.steps)" -split ' ' | Where-Object { $_ })) { $n, $m = $s -split '='; $steps[$n] = [double]$m }
        @{ Minutes = [double]$_.minutes; Changes = [int]$_.count; Steps = $steps }
    }
}
# What one release costs right now, with one branch in it.
function Get-CycleMinutes { [Math]::Round((Get-RunModel @(Get-PastRuns)).One, 1) }
# The steps every release has, in order.
$StepNames = @($Pipe.Settings.suite.checks | Where-Object { $_ -and $_.on -ne 'merge' } | Where-Object { -not $_.in } | Sort-Object { Get-LayerRank $_ } -Stable | ForEach-Object { $_.name })
# When each step of the run that began at $start (UTC) ended, in minutes, from its logs. The newest log of a run under way
# is a step that may not have ended, so it's left out.
function Get-RunSteps([datetime]$start, [switch]$Finished) {
    $steps = @{}; $from = $start.AddSeconds(-5).ToString('yyyyMMddTHHmmssZ')
    $dir = Get-ChildItem $logs -Directory -Filter 'integrate-*' | Where-Object { $_.Name.Substring(10) -ge $from } | Sort-Object Name | Select-Object -First 1
    if (-not $dir) { return $steps }
    $files = @(Get-ChildItem $dir.FullName -Recurse -File -Filter *.log | Where-Object { $_.Name -match '^\d\d-[\w-]+\.log$' } | Sort-Object LastWriteTimeUtc)
    if (-not $Finished) { $files = @($files | Select-Object -SkipLast 1) }
    foreach ($f in $files) { $steps[($f.BaseName -replace '^\d\d-', '')] = [Math]::Round(($f.LastWriteTimeUtc - $start).TotalMinutes, 2) }
    $steps
}
function Add-RunTime([double]$minutes, [string]$kind, [string[]]$branches) {
    $before = Get-CycleMinutes
    $done = Get-RunSteps (Get-Date).ToUniversalTime().AddMinutes(-$minutes) -Finished
    [pscustomobject]@{ finished = (Get-Date).ToUniversalTime().ToString('o'); minutes = [Math]::Round($minutes, 1); kind = $kind; count = $branches.Count; branches = ($branches -join ' '); steps = (($done.GetEnumerator() | Sort-Object Value | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join ' ') } |
        Export-Csv $runsFile -Append
    $after = Get-CycleMinutes
    Log "RUN TIME: $([Math]::Round($minutes, 1)) min ($kind, $($branches.Count) branch(es)). Typical release: $after min$(if ($after -ne $before) { " (was $before)" })."
}

# Does this commit reach the app, so that it needs a release? Asks the suite's own planner. Cached per commit.
$script:reaches = @{}
function Test-NeedsRelease([string]$sha) {
    if ($script:reaches.ContainsKey($sha)) { return $script:reaches[$sha] }
    $ErrorActionPreference = 'Continue'
    $dir = Join-Path $state 'plan'; Remove-Item (Join-Path $dir 'RELEASE.txt') -ErrorAction SilentlyContinue
    $mb = git merge-base $main $sha
    & (Get-Process -Id $PID).Path -NoProfile -File (Join-Path $PSScriptRoot 'integration-suite.ps1') -LogDir $dir -Base $mb -Head $sha -PlanOnly *> $null
    $r = Join-Path $dir 'RELEASE.txt'
    $script:reaches[$sha] = -not ((Test-Path $r) -and (Get-Content $r -Raw).Trim() -eq 'no')   # unknown counts as yes
    $script:reaches[$sha]
}

# A short title for a queued commit nobody registered: the subject of the branch's first own commit, cut to its first
# clause if that says enough (4 words or more), and to 7 words.
function Get-CommitTitle([string]$from, [string]$to) {
    $s = git log --reverse --no-merges --format=%s "$from..$to" 2>$null | Where-Object { $_ -notmatch '^(Integration failed|Revert )' } | Select-Object -First 1
    if (-not $s -or @($s -split '\s+').Count -le 8) { return $s }
    $clause = ($s -split '[:;,](?=\s)')[0]
    if (@($clause -split '\s+').Count -ge 4) { $s = $clause }
    $words = @($s -split '\s+')
    if ($words.Count -le 8) { $s } else { ($words[0..6] -join ' ') + [char]0x2026 }
}

# Matches the registered work (one file per branch, written by work) with the queue.
# Returns @{ Working = entries still being built; Queued = branch -> entry }.
# A worker counts as coming only while its session is open and busy: one that is waiting for the owner has no
# meaningful finish time, so the queue isn't held for it.
function Sync-Work($queue, $seen) {
    $working = @(); $queued = @{}; $now = (Get-Date).ToUniversalTime()
    $correction = Get-EstimateCorrection $(if (Test-Path $estimatesFile) { [double[]]@(Import-Csv $estimatesFile | ForEach-Object { [double]$_.actual / [double]$_.estimated }) } else { @() })
    foreach ($f in (Get-ChildItem $workDir -Filter *.json -ErrorAction SilentlyContinue)) {
        try { $e = Get-Content $f.FullName -Raw | ConvertFrom-Json -AsHashtable -DateKind String; $started = Get-Utc $e.started } catch { Log "WORK: can't read $($f.Name): $($_.Exception.Message)"; continue }
        $aside = $false
        if ($e.state -eq 'working' -and (Test-Path $e.worktree)) {
            $b = git -C $e.worktree branch --show-current 2>$null
            if ($b -and $b -ne $e.branch) {   # renamed since it was registered, or set aside for another branch
                if (git rev-parse --verify --quiet "refs/heads/$($e.branch)") { $aside = $true } else { $e.branch = $b }
            }
        }
        $item = $queue | Where-Object { $_.Branch -eq $e.branch } | Select-Object -First 1
        if ($e.state -eq 'queued') {
            if ($item) { $queued[$e.branch] = $e } else { Remove-Item $f.FullName }   # integrated or sent back
            continue
        }
        $elapsed = ($now - $started).TotalMinutes
        if ($item -and (Get-Utc $seen[$item.Key]) -ge $started) {
            $actual = [Math]::Max(1, [Math]::Round(((Get-Utc $seen[$item.Key]) - $started).TotalMinutes, 1))
            [pscustomobject]@{ finished = $seen[$item.Key]; branch = $e.branch; estimated = $e.first; actual = $actual; summary = $e.summary } | Export-Csv $estimatesFile -Append
            $e.state = 'queued'; $e | ConvertTo-Json | Set-Content $f.FullName -Encoding utf8
            Log "WORK: $($e.branch) arrived after $actual min (estimated $($e.first)), urgency $($e.urgency)."
            $queued[$e.branch] = $e; continue
        }
        $s = Get-LiveSession $e.worktree
        if (-not $s) { if ($elapsed -gt 240) { Remove-Item $f.FullName; Log "WORK: dropped $($e.branch): registered $([Math]::Round($elapsed)) min ago and its session is closed." }; $status = 'closed' }
        elseif ($aside) { $status = 'aside' }
        # Only a session that asks (a question or a permission: "waiting") is waiting for the owner. An idle one with work
        # still running under it (a test run in the background) is busy; idle with nothing running is just idle.
        # Without this, a worker waiting on its own tests shows as waiting for the owner.
        elseif ($s.StatusAt -and ($now - [datetimeoffset]::FromUnixTimeMilliseconds($s.StatusAt).UtcDateTime).TotalMinutes -gt 3 -and $s.Status -in 'idle', 'waiting') {
            $status = Get-WorkerStatus $s.Status (Test-ChildWork $s.Pid)
        }
        else { $status = 'busy' }
        $left = Get-RemainingMinutes $e.estimate $elapsed $correction
        $working += @{ Branch = $e.branch; Title = $e.summary; Urgency = $e.urgency; Started = $e.started; Session = $s.Name; SessionId = $s.Id; Status = $status
            Remaining = $(if ($status -eq 'busy') { $left }); Late = ($elapsed -ge $e.estimate * $correction); Due = $started.AddMinutes($e.estimate * $correction) }
    }
    @{ Working = $working; Queued = $queued }
}

# Files of a release marked upload in release.artifacts go to the project's Google Drive folder, through the Drive API when
# it's connected and the connector otherwise. Done files are kept in drive-uploads.txt; a failed upload is retried hourly.
# Only the latest release stays in that folder: the same run moves everything older into "Older releases".
$driveOn = [bool]$Pipe.Settings.drive.enabled -and [bool]$Pipe.Settings.drive.builds
if ($Pipe.Settings.drive.enabled -and -not $driveOn) { Log 'DRIVE: on, but there is no drive.builds folder id: nothing is uploaded.' }
$driveDone = Join-Path $state 'drive-uploads.txt'
$driveTried = @{}
$driveTooBig = @{}   # files over the connector's limit, logged once per watcher run, not hourly

# The kept releases' files to upload, oldest version first: @{ Version; File }.
function Get-DriveUploads {
    $names = @($Pipe.Settings.release.artifacts | Where-Object { $_ -and $_.upload } | ForEach-Object { $_.as })
    foreach ($d in @(Get-ChildItem $Pipe.Releases -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^v\d+\.\d+\.\d+$' } | Sort-Object { [version]$_.Name.Substring(1) })) {
        $v = $d.Name.Substring(1)
        foreach ($n in $names) { $f = Join-Path $d.FullName $n.Replace('{version}', $v); if (Test-Path $f) { @{ Version = $v; File = (Get-Item $f) } } }
    }
}
function Test-Uploaded([string]$name) { (Test-Path $driveDone) -and @(Get-Content $driveDone | ForEach-Object { ($_ -split "`t")[0] }) -contains $name }

# Returns .Id and .Files (the folder's files, for the tidy rules).
function Send-DriveUpload([string]$path, [string]$name, [string]$folder) {
    if (Test-DriveConnected) {
        $up = Send-DriveFile $path $name $folder
        return [pscustomobject]@{ Id = $up.Id; Files = $null; Api = $true }
    }
    $up = Send-DriveFileViaConnector $path $name $folder
    [pscustomobject]@{ Id = $up.Id; Files = $up.Files; Api = $false }
}
function Move-DriveTidy($up, [scriptblock]$rule) {
    $from = $Pipe.Settings.drive.builds; $to = $Pipe.Settings.drive.older
    if (-not $to) { return 0 }
    if ($up.Api) { return Move-DriveFiles (& $rule (Get-DriveFiles $from)) $from $to }
    Move-DriveFilesViaConnector (& $rule $up.Files) $from $to
}

function Sync-DriveBuilds {
    if (-not $driveOn) { return }
    $all = @(Get-DriveUploads); if (-not $all.Count) { return }
    $newest = $all[-1].Version
    foreach ($a in $all) {
        $name = $a.File.Name
        if (Test-Uploaded $name) { continue }
        if ($driveTried[$name] -and ((Get-Date) - $driveTried[$name]).TotalMinutes -lt 60) { continue }
        if (-not (Test-DriveConnected) -and -not (Test-DriveConnectorFits $a.File.Length)) {
            if (-not $driveTooBig[$name]) {
                $driveTooBig[$name] = $true
                Log "DRIVE: $name is $([math]::Round($a.File.Length / 1MB, 1)) MB, over the Drive connector's limit (about 7.2 MB); not uploaded. Tell the owner if it's the newest."
            }
            continue
        }
        $driveTried[$name] = Get-Date
        $older = $a.Version -ne $newest -and $Pipe.Settings.drive.older   # a late retry of an older one
        try { $up = Send-DriveUpload $a.File.FullName $name $(if ($older) { $Pipe.Settings.drive.older } else { $Pipe.Settings.drive.builds }) }
        catch { Log "DRIVE UPLOAD FAILED for ${name}: $($_.Exception.Message) Retrying in an hour."; continue }
        "$name`t$($up.Id)`t$(Get-Date -Format o)" | Add-Content $driveDone
        Log "DRIVE: $name is uploaded$(if ($older) { ' to Older releases' }) (id $($up.Id))."
        if (-not $older) {
            try {
                $moved = Move-DriveTidy $up { param($f) Get-ReleaseTidyMoves $a.Version $f }
                if ($moved) { Log "DRIVE: moved $moved older file(s) to Older releases." }
            } catch { Log "DRIVE: couldn't move the older files ($($_.Exception.Message)); the next release tries again." }
        }
    }
}

# Works out what's queued and what's coming, and fills in each queued item. Sets $script:view for the board.
function Update-View($refs) {
    $now = (Get-Date).ToUniversalTime()
    $queue = @($refs | Where-Object { $_ } | ForEach-Object { $_.Branch = $_.Ref -replace '^ready/', ''; $_.Key = "$($_.Ref)@$($_.Sha)"; $_ })
    $keys = @($queue | ForEach-Object { $_.Key })
    $seen = Read-Map $seenFile; $solo = Read-Map $soloFile; $attempts = Get-Attempts; $free = Read-Map $busyTriesFile
    foreach ($map in $seen, $solo, $attempts, $free) { foreach ($k in @($map.Keys)) { if ($keys -notcontains $k) { $map.Remove($k) } } }   # left the queue
    foreach ($k in $keys) { if (-not $seen[$k]) { $seen[$k] = $now.ToString('o') } }
    $seen | ConvertTo-Json | Set-Content $seenFile; $solo | ConvertTo-Json | Set-Content $soloFile; $attempts | ConvertTo-Json | Set-Content $attemptsFile; $free | ConvertTo-Json | Set-Content $busyTriesFile
    $work = Sync-Work $queue $seen
    foreach ($q in $queue) {
        $e = $work.Queued[$q.Branch]
        $q.Urgency = if ($e) { $e.urgency } else { 'normal' }
        $q.Title = [string]$(if ($e) { $e.summary } else { Get-CommitTitle $main $q.Sha })
        $q.Since = $seen[$q.Key]; $q.Waited = ($now - (Get-Utc $seen[$q.Key])).TotalMinutes
        $q.Solo = [int]$solo[$q.Key]; $q.Release = Test-NeedsRelease $q.Sha
        $q.Tries = [int]($attempts[$q.Key] ?? 0)
    }
    $script:view.Queue = $queue; $script:view.Working = $work.Working
}
# The owner puts a change in a release by dragging it there on the dashboard, and the release is held until it's ready.
# release-plan.ps1 has the rules. The page names a version; it's kept as a place in line.
$script:pins = Read-Map $pinsFile; $script:boardSlots = @{}; $script:pinNote = $null
function Save-Pins { $script:pins | ConvertTo-Json | Set-Content $pinsFile }
function Test-PinRequest { [bool](Get-ChildItem $pinRequests -Filter *.json -ErrorAction SilentlyContinue | Select-Object -First 1) }
# Registered work that's coming. Pinned work counts even with no usable estimate (late, idle or waiting for the owner).
function Get-Incoming {
    @($script:view.Working | ForEach-Object {
        if ($null -ne $_.Remaining) { $_ } elseif ($script:pins.ContainsKey($_.Branch)) { $c = $_.Clone(); $c.Remaining = 30.0; $c }
    })
}
function Read-PinRequests {
    foreach ($f in (Get-ChildItem $pinRequests -Filter *.json -ErrorAction SilentlyContinue | Sort-Object Name)) {
        try { $r = Get-Content $f.FullName -Raw | ConvertFrom-Json } catch { $r = $null }
        Remove-Item $f.FullName -Force
        if (-not $r) { continue }
        $b = [string]$r.branch; $v = [string]$r.version; $busy = @($script:testing | ForEach-Object { $_.Branch })
        $item = @(@($script:view.Queue) + @($script:view.Working) | Where-Object { $_ -and $_.Branch -ceq $b -and $busy -notcontains $b })[0]
        $what = if ($item.Title) { $item.Title } else { 'That change' }
        $text = if (-not $item) { "Couldn't move it: it's no longer queued or in progress." }
                elseif (-not $v) { $script:pins.Remove($b); "$what can go in any release." }
                elseif (-not $script:boardSlots.ContainsKey($v)) { "Couldn't move ${what}: $v can't take changes any more." }
                else { $script:pins[$b] = [int]$script:boardSlots[$v]; "$what is locked into $v." }
        Save-Pins; $script:pinNote = [ordered]@{ text = $text; at = (Get-Date).ToUniversalTime().ToString('o') }
        Log "PIN: $(if ($item) { "$b`: " })$text"
    }
}
# The version the next release will get, if it's a point release. $null while releases are off: there's no next one.
function Get-NextVersion {
    if (-not $Pipe.Settings.release.enabled) { return }
    $v = Get-VersionAt $Pipe $main
    if ($v -and -not (Get-TagTrouble $Pipe)) { ,@((Get-FreeVersion $Pipe $v) -split '\.' | ForEach-Object { [int]$_ }) }
}

# The at-a-glance board: .pipeline/board.html. It's the template assets/board/index.html with the queue, the running
# integration and the history filled in on every poll, and board-server.ps1 serves it at http://127.0.0.1:<port>/<key>/.
$boardPort = [int]$Pipe.Settings.board.port; $boardKeyFile = Join-Path $state 'board-key.txt'
$boardPage = Join-Path $PSScriptRoot '../assets/board/index.html'
if (-not (Test-Path $boardKeyFile)) { [guid]::NewGuid().ToString('N') | Set-Content $boardKeyFile }
$boardKey = (Get-Content $boardKeyFile -Raw).Trim(); $boardUrl = "http://127.0.0.1:$boardPort/$boardKey/"
# So the address can always be found again: a shortcut in .pipeline (the key is local, so it's never committed), and one on
# the desktop if the project asks (board.desktop). Rewritten at every start, so a changed key or port can't leave a stale one.
$shortcut = "[InternetShortcut]`r`nURL=$boardUrl`r`nIconFile=C:\Windows\System32\imageres.dll`r`nIconIndex=144`r`n"
foreach ($f in @((Join-Path $Pipe.Dir 'Release dashboard.url')) + @(if ($Pipe.Settings.board.desktop) { Get-DesktopShortcut $Pipe })) {
    try { if (-not (Test-Path -LiteralPath $f) -or [IO.File]::ReadAllText($f) -ne $shortcut) { [IO.File]::WriteAllText($f, $shortcut); Log "BOARD: shortcut written to $f" } }
    catch { Log "BOARD: couldn't write the shortcut $f`: $($_.Exception.Message)" }
}
Log "Dashboard: $boardUrl (shortcut: .pipeline/Release dashboard.url)"
$boardServer = Start-ThreadJob -FilePath (Join-Path $PSScriptRoot 'board-server.ps1') -ArgumentList $boardPort, $boardKey, $Pipe.Dir
# The remote's page on the web, for the board's links: '' for one that has none. A name or token in the address never goes in.
function Get-WebAddress([string]$url) {
    if ($url -match '^https?://(?:[^@/]+@)?(.+?)(?:\.git)?/?$') { "https://$($Matches[1])" }
    elseif ($url -match '^(?:ssh://)?git@([^:/]+)[:/](.+?)(?:\.git)?/?$') { "https://$($Matches[1])/$($Matches[2])" }
    else { '' }
}
$sessionsFile = Join-Path $state 'branch-sessions.json'
$sessionIdsFile = Join-Path $state 'branch-session-ids.json'   # the same sessions' desktop ids, for the board's links
$script:testing = @(); $script:testingSince = $null      # the batch being integrated
$script:testingVersion = $null                           # the version it will get, fixed when it starts
$script:view = @{ Queue = @(); Working = @(); Plan = ''; Holding = $false; Blocked = $false } # what the last poll saw and decided
$script:boardSent = $null; $script:boardUpdated = $null
function Update-Board {
    $ErrorActionPreference = 'Continue'
    $names = Read-Map $sessionsFile; $ids = Read-Map $sessionIdsFile; $titles = Read-Map $titlesFile
    foreach ($q in $script:view.Queue) {
        $sess = Get-LiveSession (Get-WorkerWorktree $q.Branch)
        if ($sess -and $sess.Name) { $names[$q.Branch] = $sess.Name; if ($sess.Id) { $ids[$q.Branch] = $sess.Id } }
    }
    # Kept from the start of the work too, so the link stays once the session is closed.
    foreach ($w in $script:view.Working) { if ($w.Session) { $names[$w.Branch] = $w.Session; if ($w.SessionId) { $ids[$w.Branch] = $w.SessionId } } }
    $names | ConvertTo-Json | Set-Content $sessionsFile
    $ids | ConvertTo-Json | Set-Content $sessionIdsFile
    $card = { param($q, $since) [ordered]@{ branch = $q.Branch; title = $q.Title; sha = $q.Sha; since = $since; urgency = $q.Urgency; session = $names[$q.Branch]; sessionId = $ids[$q.Branch]; release = [bool]$q.Release } }
    $busy = @($script:testing | ForEach-Object { $_.Branch })
    $testingNow = @($script:testing | ForEach-Object { & $card $_ $script:testingSince })
    $queue = @($script:view.Queue | Where-Object { $busy -notcontains $_.Branch } | ForEach-Object { & $card $_ $_.Since })
    $working = @($script:view.Working | ForEach-Object {
        [ordered]@{ branch = $_.Branch; title = $_.Title; since = $_.Started; urgency = $_.Urgency; session = $names[$_.Branch]; sessionId = $ids[$_.Branch]; status = $_.Status; late = $_.Late; due = $_.Due.ToString('yyyy-MM-ddTHH:mm:ssZ') }
    })
    # Titles for lines older than this feature, or run by hand: from the branch's merge commit nearest that time.
    $lines = @(Get-History | Where-Object { $_.Branch -ne '-' } | Select-Object -Last 40)
    $missing = @($lines | Where-Object { -not $titles.ContainsKey("$($_.When)|$($_.Branch)") })
    if ($missing.Count) {
        $merges = @(git log --merges --format='%H|%cI|%s' --grep='^Integrate ' $trunk | ForEach-Object { $h, $d, $s = $_ -split '\|', 3; if ($s -match '^Integrate (\S+) \(ready') { @{ Sha = $h; At = (Get-Utc $d); Branch = $Matches[1] } } })
        foreach ($l in $missing) {
            $at = Get-Utc $l.When
            $m = $merges | Where-Object { $_.Branch -eq $l.Branch } | Sort-Object { [Math]::Abs(($_.At - $at).TotalMinutes) } | Select-Object -First 1
            $titles["$($l.When)|$($l.Branch)"] = [string]$(if ($m) { Get-CommitTitle "$($m.Sha)^1" "$($m.Sha)^2" })
        }
        $titles | ConvertTo-Json | Set-Content $titlesFile -Encoding utf8
    }
    $hist = @($lines | ForEach-Object { [ordered]@{ when = $_.When; branch = $_.Branch; title = $titles["$($_.When)|$($_.Branch)"]; outcome = $_.Outcome; detail = $_.Detail; session = $names[$_.Branch]; sessionId = $ids[$_.Branch] } })
    [array]::Reverse($hist)
    $latest = Get-LatestTag $Pipe
    $drive = if ($driveOn -and (Test-Path $driveDone)) { (@(Get-Content $driveDone | ForEach-Object { ($_ -split "`t")[0] }) | Select-Object -Last 3) -join ', ' } else { '' }
    $board = [ordered]@{ repo = $Pipe.Name; trunk = $trunk; main = (git rev-parse --short $main 2>$null); latest = $latest
        holding = $script:view.Holding; cycle = (Get-CycleMinutes); working = $working; testing = $testingNow; queue = $queue; history = $hist; drive = $drive; prereleases = @(Get-PrereleaseBoard); waiting = @(Get-WaitingSessions) }
    $ErrorActionPreference = 'Stop'
    $sig = $board | ConvertTo-Json -Depth 6 -Compress
    $changed = $sig -ne $script:boardSent
    if ($changed) { $script:boardUpdated = (Get-Date).ToUniversalTime().ToString('o') }
    $board['updated'] = $script:boardUpdated
    # What each branch is expected in, and when. Outside $sig, so a moving forecast isn't a "change".
    $board['plan'] = $script:view.Plan
    $board['releases'] = @(); $script:boardSlots = @{}; $board['pinNote'] = $script:pinNote
    $next = if ($script:testing.Count) { $script:testingVersion } else { Get-NextVersion }
    if ($next -and -not $script:view.Blocked) {
        $past = @(Get-PastRuns); $model = Get-RunModel $past
        $run = if ($script:testing.Count) { @{ Branches = $busy; Release = [bool]($script:testing | Where-Object { $_.Release }); Elapsed = ((Get-Date).ToUniversalTime() - (Get-Utc $script:testingSince)).TotalMinutes } }
        if ($run -and $run.Release) { $run.RunMinutes = Get-RunLength $past (Get-RunSteps (Get-Utc $script:testingSince)) $run.Elapsed ($model.One + $model.Extra * ($busy.Count - 1)) $StepNames }
        $wait = @($script:view.Queue | Where-Object { $busy -notcontains $_.Branch -and $_.Tries -lt $MaxAttempts })
        $n = 0; $coming = Get-Incoming; $pins = Resolve-Pins $script:pins $wait $coming; $place = -1
        $board['releases'] = @(Get-ReleaseForecast $wait $coming (Get-CycleMinutes) (Test-Path $releaseNowFile) $run $model.Extra ([double]$Watch.saveFactor) ([double]$Watch.settle) ([bool]$holdMissed) $pins | ForEach-Object {
            $utc = (Get-Date).ToUniversalTime(); $now = $run -and $run.Release -and $n -eq 0
            $at = if ($now) { (Get-Utc $script:testingSince).AddMinutes($run.RunMinutes) } else { $utc.AddMinutes($_.Ready) }
            $version = "v$($next[0]).$($next[1]).$($next[2] + $n++)"
            if ($null -ne $_.Slot) { $script:boardSlots[$version] = $_.Slot; $place = [Math]::Max($place, $_.Slot) }
            [ordered]@{ version = $version; open = $null -ne $_.Slot; held = @($_.Held); pinned = @($_.Branches | Where-Object { $pins.ContainsKey($_) }); running = [bool]$now; start = $utc.AddMinutes($_.Start).ToString('yyyy-MM-ddTHH:mm:ssZ'); at = $at.ToString('yyyy-MM-ddTHH:mm:ssZ'); branches = @($_.Branches) }
        })
        # One more than is planned, to move a change out of all of them.
        $board['after'] = "v$($next[0]).$($next[1]).$($next[2] + $n)"; $script:boardSlots[$board['after']] = $place + 1
    }
    # An open page loads board-data.js every 15 seconds. It's written on every poll, so "checked" shows that the watcher
    # is alive, and moved into place, so the page never reads half of it. "<" is a JSON escape so no text in it can end a
    # script.
    $board['checked'] = (Get-Date).ToUniversalTime().ToString('o')
    # For the page's links: a branch opens its worktree in VS Code if it has one, otherwise GitHub. Hashes open on GitHub.
    $board['repoUrl'] = Get-WebAddress "$(git remote get-url $remote 2>$null)"
    $trees = @{}; $path = $null; $shown = @(@($testingNow) + @($queue) + @($working) + @($hist) + @($board['waiting']) | ForEach-Object { $_.branch })
    foreach ($l in (git worktree list --porcelain)) { if ($l -like 'worktree *') { $path = $l.Substring(9) } elseif ($l -like 'branch refs/heads/*' -and $shown -contains $l.Substring(18)) { $trees[$l.Substring(18)] = $path } }
    $board['worktrees'] = $trees
    # An open page reloads itself when its template has changed.
    $board['page'] = (Get-FileHash $boardPage).Hash.Substring(0, 12); $board['live'] = $boardUrl
    $safe = ($board | ConvertTo-Json -Depth 6 -Compress).Replace('<', [string][char]92 + 'u003c')
    $utf8 = [Text.UTF8Encoding]::new($false); $data = Join-Path $Pipe.Dir 'board-data.js'
    [IO.File]::WriteAllText("$data.tmp", "window.__BOARD__ = $safe;", $utf8); Move-Item "$data.tmp" $data -Force
    # The page has the data built in as well: some viewers (Claude's own pane) show one file and can't load another.
    $page = [IO.File]::ReadAllText($boardPage); $html = Join-Path $Pipe.Dir 'board.html'
    [IO.File]::WriteAllText("$html.tmp", $page.Replace('</head>', "<script>window.__BOARD__ = $safe;</script>`n</head>"), $utf8); Move-Item "$html.tmp" $html -Force
    $script:boardSent = $sig
}

# The coordinator's runbook. Given as a file to read, so it's the same whatever the plugin is called.
$runbook = ([IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../integrate/SKILL.md'))) -replace '\\', '/'

# A platform's own housekeeping, every poll and every half minute of a run (watcher.tick, a script; it may use Log).
function Invoke-Tick {
    if (-not $Watch.tick) { return }
    try { & (Expand-Command $Pipe $Watch.tick) } catch { Log "TICK: error: $($_.Exception.Message)" }
}

# Settings and plugin updates take effect without anyone restarting the watcher: it ends with 75, and the launcher starts it
# again from wherever the plugin is now. Only between runs, and never on settings that can't be read.
function Get-Fingerprint {
    $config = if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { Join-Path $HOME '.claude' }
    $files = (Join-Path $root '.claude/pipeline.json'), (Join-Path $Pipe.Dir 'local.json'), (Join-Path $config 'plugins/installed_plugins.json')
    (@($files | ForEach-Object { if (Test-Path $_) { (Get-FileHash $_).Hash } else { '-' } }) + (Test-Path $PSCommandPath)) -join ' '
}
$fingerprint = Get-Fingerprint; $script:badPrint = ''
function Test-Changed {
    if (-not $env:APP_PIPELINE_LAUNCHED) { return $false }
    $now = Get-Fingerprint
    if ($now -eq $fingerprint -or $now -eq $script:badPrint) { return $false }
    try { $null = Get-Pipeline $root; $true } catch { $script:badPrint = $now; Log "SETTINGS: $($_.Exception.Message) Going on with the old ones."; $false }
}

# Cleans up after a run, however it ended: a merge half done, or merged and not pushed, would go out with the next one. Returns
# why it can't yet, or nothing. The caller holds the lock.
function Complete-Run {
    $run = Read-Map $runFile; if (-not $run.began) { return }
    $began = Get-Utc $run.began; $old = Get-Process -Id ([int]$run.pid) -ErrorAction SilentlyContinue
    if ($old -and [Math]::Abs(($old.StartTime.ToUniversalTime() - (Get-Utc $run.started)).TotalSeconds) -lt 2) {   # its watcher was killed, it wasn't
        if (((Get-Date).ToUniversalTime() - $began).TotalMinutes -lt $RunLimit) { return "a coordinator that an earlier watcher started is still at work (pid $($run.pid))" }
        $old.Kill($true); $null = $old.WaitForExit(15000)
    }
    try { $did = Restore-Trunk $Pipe $began } catch { return "the last run left something behind on ${trunk}: $($_.Exception.Message)" }
    if ($did) { Log "REPAIR: the last run ended early. $did" }
    Remove-Item $runFile; Get-Date -Format o | Set-Content (Join-Path $state 'run-ended')
}

# The history lines of a run that ended before it wrote them. What it had pushed and taken off the queue is in: nothing else would
# ever say so. The rest is still queued, so it's tried again.
function Add-EndedRun($batch, [bool]$late) {
    $ErrorActionPreference = 'Continue'
    $at = (Get-Date).ToUniversalTime().ToString('yyyy-MM-dd HH:mm:ss'); $why = if ($late) { "the run was stopped after $RunLimit minutes" } else { 'the run ended early' }
    $waiting = @(Get-RemoteQueue | ForEach-Object { $_.Sha })
    foreach ($q in $batch) {
        git merge-base --is-ancestor $q.Sha $main 2>$null; $in = $LASTEXITCODE -eq 0
        if ($in -and $waiting -notcontains $q.Sha -and -not (git log -1 --format=%H --fixed-strings "--grep=Revert `"Integrate $($q.Branch) (ready $($q.Sha.Substring(0, 7)))" $main)) {
            $tag = @(git tag --contains $q.Sha --list 'v*' --sort=v:refname)[0]
            Add-Content $Pipe.History "${at}Z | $($q.Branch) | $(if ($tag) { "released $tag" } else { 'merged (no release)' }) | $why, after its push"
        } elseif ($late) { Add-Content $Pipe.History "${at}Z | $($q.Branch) | infra | $why" }
    }
}

$lastNotReady = $null; $lastPlan = $null; $exit = 0
# A hold for registered work that comes in after its time ends the chance of another for the same queue (Get-ReleaseDecision -NoHold).
$holdTargets = @(); $holdDeadline = $null; $holdMissed = $false
try {
    while ($true) {
        if ($boardServer -and $boardServer.State -in 'Failed', 'Completed', 'Stopped') { Log "BOARD: $boardUrl isn't served: $($boardServer.JobStateInfo.Reason.Message)"; $boardServer = $null }
        $ranOne = $false
        try {
            Update-View (Get-Queue)
            $queue = $script:view.Queue; $attempts = Get-Attempts; $solo = Read-Map $soloFile
            foreach ($q in ($queue | Where-Object { $_.Tries -eq $MaxAttempts })) {
                Log "BLOCKED: $($q.Key) is still queued after $MaxAttempts runs. Read .pipeline/logs/integration-history.md, then push a new commit to it or delete the ref. The others go on without it."
                $attempts[$q.Key] = $q.Tries + 1; $attempts | ConvertTo-Json | Set-Content $attemptsFile
            }
            $able = @($queue | Where-Object { $_.Tries -lt $MaxAttempts })

            $notReady = if ($able.Count -gt 0) { Get-HandRun $Pipe }
            if (-not $notReady -and (Test-Path $runFile)) { $l = Open-Lock $Pipe; if ($l) { try { $notReady = Complete-Run } finally { $l.Dispose() } } }
            if ($able.Count -and -not $notReady) { $notReady = Get-NotReadyReason $Pipe }
            # The owner's "release now" doesn't wait for a calmer computer.
            if ($able.Count -and -not $notReady -and -not (Test-Path $releaseNowFile)) { $notReady = Get-BusyHold $busyFile { Test-ComputerBusy ([double]$Watch.busyAt) ([double]$Watch.roomGb) } }
            if ($notReady) {
                if ($notReady -ne $lastNotReady) { Log "WAITING: $($able.Count) queued, but $notReady. Claude won't run until that's fixed." }
            } elseif ($lastNotReady) { Log 'Ready again.' }
            $lastNotReady = $notReady

            $cycle = Get-CycleMinutes
            $releaseNow = Test-Path $releaseNowFile
            if ($releaseNow -and -not $able.Count) { Remove-Item $releaseNowFile; $releaseNow = $false; Log 'PLAN: asked to release now, but nothing is queued.' }
            Read-PinRequests
            $incoming = Get-Incoming
            $pinned = Resolve-Pins $script:pins $able $incoming
            foreach ($k in @($script:pins.Keys | Where-Object { -not $pinned.ContainsKey($_) })) { Log "PIN: $k is no longer queued or in progress, so no release waits for it." }
            $script:pins = $pinned; Save-Pins
            if (-not $able.Count) { $holdTargets = @(); $holdDeadline = $null; $holdMissed = $false }
            if ($holdDeadline -and -not $holdMissed) {
                if (@($holdTargets | Where-Object { $able.Branch -contains $_ }).Count) { $holdDeadline = $null; $holdTargets = @() }   # it arrived: the hold worked
                elseif ((Get-Date) -gt $holdDeadline) { $holdMissed = $true; Log "PLAN: the hold for $($holdTargets -join ', ') ran out and it hasn't queued: no second hold for registered work on this queue." }
            }
            $plan = Get-ReleaseDecision $able $incoming $cycle $releaseNow ([double]$Watch.saveFactor) ([double]$Watch.settle) $holdMissed $script:pins
            # Only a hold for work that isn't queued yet counts: the settle time waits on branches that are already here.
            # A hold for a pin has no deadline.
            $waitingOn = @($plan.WaitFor | Where-Object { -not $plan.Pinned -and $able.Branch -notcontains $_ })
            if ($waitingOn.Count) {
                if (("$($waitingOn | Sort-Object)") -ne ("$($holdTargets | Sort-Object)")) { $holdTargets = $waitingOn; if (-not $holdDeadline) { $holdDeadline = (Get-Date).AddMinutes($plan.WaitMinutes) } }   # switching targets keeps the first deadline
            }
            $planText = if ($notReady) { "Can't start: $notReady." }
                        elseif ($plan.Pinned) { "Held, probably until about $((Get-Date).AddMinutes($plan.WaitMinutes).ToString('h:mm tt')): $($plan.Why)." }
                        elseif ($plan.WaitFor.Count) { "Holding until about $((Get-Date).AddMinutes($plan.WaitMinutes).ToString('h:mm tt')): $($plan.Why)." }
                        else { '' }
            $script:view.Plan = $planText; $script:view.Holding = [bool]$plan.WaitFor.Count; $script:view.Blocked = [bool]$notReady
            $planKey = "$($able.Branch -join ',') / $($plan.WaitFor -join ',')"
            if ($plan.WaitFor.Count -and $planKey -ne $lastPlan) { Log "PLAN: $($able.Count) queued. $planText" }
            $lastPlan = $planKey

            if ($plan.Go.Count -and -not $notReady) {
                $batch = @($able | Where-Object { $plan.Go -contains $_.Branch })
                # Only a release starts a new queue: a docs or tooling branch sent ahead alone leaves the hold as it was.
                if (@($batch | Where-Object { $_.Release }).Count) { $holdTargets = @(); $holdDeadline = $null; $holdMissed = $false }
                $lock = $null
                try { $lock = [IO.File]::Open($lockPath, 'OpenOrCreate', 'ReadWrite', 'None') } catch { Log 'Integration lock is held (someone integrating by hand?); waiting.' }
                # Asked again with the lock held: one by hand may have started since.
                if ($lock -and ($hand = Get-HandRun $Pipe)) { $lock.Dispose(); $lock = $null; Log "WAITING: $hand." }
                if ($lock) {
                    $began = Get-Date
                    try {
                        $lock.SetLength(0)
                        $w = [IO.StreamWriter]::new($lock); $w.WriteLine("$PID"); $w.WriteLine((Get-Date -Format o)); $w.Flush()
                        if ($releaseNow -and -not $plan.Jump) { Remove-Item $releaseNowFile -ErrorAction SilentlyContinue }
                        foreach ($q in $batch) {
                            $attempts[$q.Key] = $q.Tries + 1
                            # Where the worker lives, found now: a merged worktree with no session in it is removed.
                            $q.Worktree = Get-WorkerWorktree $q.Branch
                        }
                        $attempts | ConvertTo-Json | Set-Content $attemptsFile
                        $runLog = Join-Path $logs "claude-$(Get-Date -Format 'yyyyMMdd-HHmmss').log"
                        Log "PLAN: integrating $($batch.Count) of $($queue.Count) queued ($($plan.Why)): $($batch.Key -join ', '). Log $runLog."
                        if (@($batch | Where-Object { $_.Release }).Count) { $script:pins = Step-Pins $script:pins @($batch.Branch) ([bool]$plan.Jump) } else { foreach ($b in $batch.Branch) { $script:pins.Remove($b) } }
                        Save-Pins
                        $script:testing = $batch; $script:testingVersion = Get-NextVersion; $script:testingSince = $began.ToUniversalTime().ToString('o')
                        try { Update-Board } catch { Log "BOARD: error: $($_.Exception.Message)" }
                        $before = @(Get-History).Count
                        $env:APP_PIPELINE_LOCK_HELD = $Pipe.Key
                        if (Test-Path $tokenFile) {
                            $sec = (Get-Content $tokenFile -Raw).Trim() | ConvertTo-SecureString
                            $env:CLAUDE_CODE_OAUTH_TOKEN = [Net.NetworkCredential]::new('', $sec).Password
                        }
                        $ErrorActionPreference = 'Continue'
                        $prompt = "You are the Release Coordinator. Read $runbook and follow it exactly. The batch: $(($batch | ForEach-Object { "$($_.Branch)@$($_.Sha)" }) -join ' ')"
                        # In the background, so the board stays current during the run.
                        $proc = Start-Process $claude -PassThru -NoNewWindow -RedirectStandardOutput $runLog -RedirectStandardError "$runLog.err" `
                            -ArgumentList '-p', "`"$prompt`"", '--allowedTools', $Watch.tools
                        $null = $proc.Handle   # without this, ExitCode is empty once it ends
                        Save-Json $runFile @{ pid = $proc.Id; started = $proc.StartTime.ToUniversalTime().ToString('o'); began = $began.ToUniversalTime().ToString('o') }
                        $ticks = 0; $late = $false
                        while (-not $proc.WaitForExit(1000)) {
                            if (((Get-Date) - $began).TotalMinutes -gt $RunLimit) { $late = $true; $proc.Kill($true); $null = $proc.WaitForExit(15000); break }
                            if (++$ticks % 30 -and -not (Test-PinRequest)) { continue }
                            try { Update-View (Get-RemoteQueue); Read-PinRequests; Update-Board } catch { Log "BOARD: error during the run: $($_.Exception.Message)" }
                            Invoke-Tick
                        }
                        $code = $proc.ExitCode
                        if ((Get-Item "$runLog.err").Length) { Get-Content "$runLog.err" | Add-Content $runLog }; Remove-Item "$runLog.err"
                        $ErrorActionPreference = 'Stop'
                        Remove-Item Env:APP_PIPELINE_LOCK_HELD, Env:CLAUDE_CODE_OAUTH_TOKEN -ErrorAction SilentlyContinue
                        Log "The coordinator finished (exit $code): $((Get-Content $runLog -Tail 2) -join ' | ')"
                        $script:testing = @()
                        $left = Complete-Run; if ($left) { Log "WARNING: $left." }
                        if ($late) { Log "STOPPED: the coordinator was still running after $RunLimit minutes (watcher.runMinutes)." }
                        $has = @(Get-History | Select-Object -Skip $before | ForEach-Object { $_.Branch }); $silent = @($batch | Where-Object { $has -notcontains $_.Branch })
                        if ($silent.Count) { Add-EndedRun $silent $late }

                        $new = @(Get-History | Select-Object -Skip $before)
                        $titles = Read-Map $titlesFile; $isSplit = $false; $attempts = Get-Attempts; $solo = Read-Map $soloFile
                        foreach ($q in $batch) {
                            $q.Last = $new | Where-Object { $_.Branch -eq $q.Branch } | Select-Object -Last 1
                            if (-not $q.Last) { Log "WARNING: no history line for $($q.Branch); its worker isn't told."; continue }
                            $titles["$($q.Last.When)|$($q.Branch)"] = $q.Title
                            if ($q.Last.Outcome -eq 'split' -and $batch.Count -gt 1) { $isSplit = $true; $solo[$q.Key] = [int][Math]::Ceiling($batch.Count / 2); $attempts.Remove($q.Key) }
                        }
                        $titles | ConvertTo-Json | Set-Content $titlesFile -Encoding utf8
                        # A run that got too little of this computer isn't an attempt.
                        if (Test-BusyMark $busyFile $began) {
                            $free = Read-Map $busyTriesFile
                            foreach ($q in ($batch | Where-Object { $_.Last })) {
                                if (Test-FreeRetry $free $q.Key $q.Last.Outcome $true) { $attempts[$q.Key] = $q.Tries; Log "PLAN: $($q.Key) got too little of this computer, so that run doesn't count. It runs again once the computer is calmer." }
                            }
                            $free | ConvertTo-Json | Set-Content $busyTriesFile; $attempts | ConvertTo-Json | Set-Content $attemptsFile
                        }
                        if ($isSplit) {
                            $solo | ConvertTo-Json | Set-Content $soloFile; $attempts | ConvertTo-Json | Set-Content $attemptsFile
                            Log 'PLAN: the batch failed together, so nothing was merged. Testing it again in halves.'
                        }
                        foreach ($q in ($batch | Where-Object { $_.Last })) {
                            try { Send-OutcomeNotices $q.Branch $q.Sha $q.Worktree $q.Last } catch { Log "NOTIFY: error for $($q.Branch): $($_.Exception.Message)" }
                        }
                        # The full run: tests, builds, upload and notices, since the next one can't start before that.
                        $outcomes = @($batch | ForEach-Object { $_.Last.Outcome })
                        $kind = if ($outcomes -match '^released') { 'release' } elseif ($outcomes -match '^merged') { 'merge' } else { 'failed' }
                        Add-RunTime ((Get-Date) - $began).TotalMinutes $kind @($batch.Branch)
                        # Plan again at once if anything left the queue or the batch was split; otherwise wait a poll.
                        $left = @(Get-Queue | ForEach-Object { "$($_.Ref)@$($_.Sha)" })
                        $ranOne = $isSplit -or [bool]($batch | Where-Object { $left -notcontains $_.Key })
                    } finally { $script:testing = @(); $lock.Dispose() }
                }
            }
        } catch { Log "Watcher error: $($_.Exception.Message) ($($_.InvocationInfo.ScriptLineNumber))" }
        if (-not $ranOne) { try { Sync-DriveBuilds } catch { Log "DRIVE: error: $($_.Exception.Message)" } }
        if (-not $ranOne) { try { Invoke-PrereleaseLane } catch { Log "PRERELEASE: error: $($_.Exception.Message) ($($_.InvocationInfo.ScriptLineNumber))" } }
        try { Update-Board } catch { Log "BOARD: error: $($_.Exception.Message) ($($_.InvocationInfo.ScriptLineNumber))" }
        Invoke-Tick
        if ($Once) { break }
        if (Test-Path $stopFile) { Log 'Asked to stop.'; break }
        if (-not $ranOne -and (Test-Changed)) { Log 'The settings or the plugin changed: starting again.'; $exit = 75; break }
        if (-not $ranOne) { for ($s = 0; $s -lt $PollSeconds -and -not (Test-PinRequest) -and -not (Test-Path $stopFile); $s++) { Start-Sleep -Seconds 1 } }   # a drop on the dashboard is taken at once
    }
} finally { if ($exit -eq 75) { Set-Content $againFile $PID }; Remove-Item $pidFile, $stopFile -ErrorAction SilentlyContinue; $mutex.ReleaseMutex(); Log 'Watcher stopped.' }
exit $exit
