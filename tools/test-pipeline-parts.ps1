# The pipeline's rules, one at a time and fast: settings, versions, levels, the suite's plan, uploads, pre-releases, web links,
# worktree cleanup. No watcher, no network, no Claude; it runs wherever PowerShell 7 and git are.
#   pwsh -NoProfile -File tools/test-pipeline-parts.ps1
# The whole thing working together is tools/test-pipeline.ps1.
$ErrorActionPreference = 'Stop'
$S = Join-Path (Split-Path $PSScriptRoot -Parent) 'skills/pipeline/scripts'
. (Join-Path $S 'common.ps1')
$script:bad = 0
function Check([string]$name, $got, $want = $true) { if ("$got" -eq "$want") { Write-Host "ok    $name" } else { $script:bad++; Write-Host "FAIL  $name`: got '$got', want '$want'" } }

function Has2([string]$name, $text, [string]$pattern) { Check $name $(if ("$($text -join "`n")" -match $pattern) { 'yes' } else { "$text" }) 'yes' }

# ---- scripts that overwrite their own parameters ----
$Scan = Join-Path $S 'check-scripts.ps1'; $C = Join-Path ([IO.Path]::GetTempPath()) "check-scripts-$PID"; New-Item -ItemType Directory $C | Out-Null
try {
    function Scan([string]$code, [string]$lib) { Set-Content "$C/a.ps1" $code; Set-Content "$C/lib.ps1" "$lib"; $said = @(& pwsh -NoProfile -File $Scan -Path "$C/a.ps1" 6>&1); "$LASTEXITCODE $($said[0] -replace '^\S*a\.ps1:')" }
    Check 'scripts: a variable that is really a switch' (Scan "param([switch]`$Full)`nif (`$Full) { 1 }`n`$full = @(1, 2)") '1 3: $full is the parameter $Full, a switch'
    Check 'scripts: in a loop, and in a block' (Scan "param([int]`$File)`n1 | ForEach-Object { foreach (`$file in 1, 2) { } }") '1 2: $file is the parameter $File'
    Check 'scripts: with the same capitals, a list in a switch' (Scan "param([switch]`$All)`n`$All = Get-ChildItem") "1 2: the switch `$All is given something that isn't true or false"
    Has2 'scripts: from one it dot-sources' (Scan "param([int]`$Limit)`n. (Join-Path `$PSScriptRoot 'lib.ps1')" "`n`$limit = 5") '^1 1: lib\.ps1:2 sets \$limit'
    Check 'scripts: in a function with parameters of its own' (Scan "function F([switch]`$On) { `$on = 'x' }") '1 1: $on is the parameter $On, a switch'
    Has2 'scripts: one that does not parse' (Scan 'if (') '^1 1: '
    Has2 'scripts: what is meant passes' (Scan "param([string[]]`$Path, [switch]`$All)`n`$Path = @(`$Path -split ','); `$All = `$Path.Count -gt 1; function G { `$path = 1 }; `$other = { param(`$x) `$all = `$x }") '^0 PASS'
    $said = @(& pwsh -NoProfile -File $Scan -Path (Split-Path $PSScriptRoot -Parent) 6>&1)
    Has2 'scripts: none in this repository does' $said '^PASS'
} finally { Remove-Item $C -Recurse -Force }

# ---- how a check's command runs ----
. (Join-Path $S 'run-bounded.ps1')
$C = Join-Path ([IO.Path]::GetTempPath()) "check-run-$PID"; New-Item -ItemType Directory $C | Out-Null
try {
    $code = Invoke-CommandLine 'Write-Host hello; Write-Error -ErrorAction Continue oops; "$((Get-Process -Id $PID).PriorityClass)"; exit 3' $C "$C/a.log" 2; $said = Get-Content "$C/a.log" -Raw
    Check 'a command: its own exit code, and its words as plain text' "$code $($said -match '(?m)^hello') $($said -match 'oops') $($said -match 'CLIXML|<Obj')" '3 True True False'
    Check 'a build at idle priority, and what it starts' "$(Invoke-CommandLine 'Start-Sleep 1; pwsh -NoProfile -Command "[string](Get-Process -Id `$PID).PriorityClass"' $C "$C/b.log" 2 'idle') $(Get-Content "$C/b.log" -Raw)".Trim() '0 Idle'
    Check 'nothing else is left behind' "$((Get-ChildItem $C).Name)" 'a.log b.log'
} finally { Remove-Item $C -Recurse -Force }

# ---- the trunk, versions and reverts, in a small repository with a remote ----
. (Join-Path $S 'restore-trunk.ps1')
$C = Join-Path ([IO.Path]::GetTempPath()) "trunk-$PID"; New-Item -ItemType Directory "$C/r/.claude", "$C/r/docs" | Out-Null
try {
    function G2 { $o = @(git -C "$C/r" -c user.name=t -c user.email=t@localhost @args 2>&1 | ForEach-Object { "$_" }); $script:c2 = $LASTEXITCODE; $o }
    function Commit2([string]$file, [string]$text, [string]$message) { Set-Content "$C/r/$file" $text; $null = G2 add -A; $null = G2 commit -m $message }
    function P2([string]$script) { Push-Location "$C/r"; try { $o = @(& pwsh -NoProfile -File "$S/$script.ps1" @args 2>&1 | ForEach-Object { "$_" }); $script:c2 = $LASTEXITCODE; "$($o -join ' ')" } finally { Pop-Location } }
    $null = git init -q -b main "$C/r"; $null = git init -q --bare "$C/o.git"; $null = G2 config core.autocrlf false; $null = G2 config user.name t; $null = G2 config user.email t@localhost; $null = G2 remote add origin "$C/o.git"
    '{ "parts": ["worker", "integrate"], "release": { "enabled": true } }' | Set-Content "$C/r/.claude/pipeline.json"; '.pipeline/' | Set-Content "$C/r/.gitignore"
    Commit2 'a.txt' 'one' 'Start'; $null = G2 push -u origin main
    $Pipe2 = Get-Pipeline "$C/r"; $since = (Get-Date).AddMinutes(-1)
    Check 'trunk: level with the remote is ready' "$(Get-NotReadyReason $Pipe2)" ''
    Commit2 'mine.txt' 'x' 'My own'
    Check 'trunk: a commit of its own is not' "$(Get-NotReadyReason $Pipe2)" "1 commit on main isn't on origin/main ('My own'). Push, or take them off main"
    Check 'trunk: repair leaves it alone' $(try { Restore-Trunk $Pipe2 $since } catch { "$_" }) "'My own' isn't on origin/main, and isn't the coordinator's"
    $null = G2 push origin main; $at = "$(G2 rev-parse HEAD)"
    $null = G2 switch -c feat; Commit2 'f.txt' 'f' 'Feature'; $fs = "$(G2 rev-parse --short=7 HEAD)"; $null = G2 switch main
    $null = G2 merge --no-ff feat -m "Integrate feat (ready $fs)"; Commit2 'v.txt' '1' 'Release v1.0.0: feat'; $null = G2 tag -a v1.0.0 -m x
    Check 'trunk: older than the run is not its doing' $(try { Restore-Trunk $Pipe2 (Get-Date).AddHours(1) } catch { "$_" }) "'Release v1.0.0: feat' isn't on origin/main, and isn't the coordinator's"
    $said = Restore-Trunk $Pipe2 $since
    Check 'trunk: what a crashed run merged is taken off, with its tag' "$($said -match '^2 commits it never pushed are off main') $("$(G2 rev-parse HEAD)" -eq $at) '$(G2 tag)'" "True True ''"
    $null = G2 merge --no-ff --no-commit feat -m "Integrate feat (ready $fs)"
    Check 'trunk: a merge half done is undone' "$(Restore-Trunk $Pipe2 $since) $(G2 status --porcelain)" 'Its merge, half done, is undone. '
    $null = G2 merge --no-ff --no-commit feat -m 'My merge'
    Check "trunk: someone else's isn't" $(try { Restore-Trunk $Pipe2 $since } catch { "$_" }) "a merge that isn't the coordinator's is under way ('My merge')"; $null = G2 merge --abort

    # A push that fails, for a reason that isn't a newer trunk.
    "#!/bin/sh`nif [ -f ../push-down ]; then echo no space left; exit 1; fi; exit 0" | Set-Content "$C/o.git/hooks/pre-receive" -NoNewline
    if (-not $IsWindows) { chmod +x "$C/o.git/hooks/pre-receive" }
    $one = { $null = G2 merge --no-ff feat -m "Integrate feat (ready $fs)"; $null = G2 tag -a v0.9.0 -m x }
    $null = New-Item "$C/push-down"; & $one; $said = P2 'push-trunk' -Base $at -Tag v0.9.0
    Check 'push: one that fails leaves the trunk as it was, and no tag' "$c2 $("$(G2 rev-parse HEAD)" -eq $at) '$(G2 tag)'" "1 True ''"; Has2 'push: and says why' $said '^NOT PUSHED \(.*(rejected|declined).*v0\.9\.0 is gone'
    & $one; Commit2 'theirs.txt' 'x' 'Made during the run'; $said = P2 'push-trunk' -Base $at -Tag v0.9.0
    Check "push: someone's own commit made meanwhile is not taken off" "$c2 $(Test-Path "$C/r/theirs.txt") $($said -match "'Made during the run' among them")" '2 True True'
    $null = G2 reset --keep $at; $null = G2 tag -d v0.9.0; Remove-Item "$C/push-down"; & $one; $said = P2 'push-trunk' -Base $at -Tag v0.9.0
    Check 'push: one that works, with its tag' "$said $c2 $(G2 rev-list --count origin/main..main) $(@(G2 ls-remote origin refs/tags/v0.9.0).Count)" 'pushed 0 0 1'
    # Back to where the next ones start. Only a throwaway remote is ever forced.
    $null = G2 push origin :refs/tags/v0.9.0; $null = G2 tag -d v0.9.0; $null = G2 reset --keep $at; $null = G2 push --force origin main

    # One integration at a time: a run by hand is known by its log folder.
    New-PipelineFolders $Pipe2; $stamp = { param($m) "integrate-$((Get-Date).ToUniversalTime().AddMinutes($m).ToString('yyyyMMddTHHmmssZ'))" }
    $h1 = & $stamp -2; $h2 = & $stamp -1; $null = New-Item -ItemType Directory "$($Pipe2.Logs)/$h1"; Check 'by hand: its own folder is no other run' (P2 'preflight' -Logs ".pipeline/logs/$h1") "ready: r, $($Pipe2.Root), trunk main on origin"
    Has2 'by hand: a folder has to be there' (P2 'preflight' -Logs ".pipeline/logs/$h2") '^not ready: make the log folder'
    $null = New-Item -ItemType Directory "$($Pipe2.Logs)/$h2"; Has2 'by hand: the second of two is refused' (P2 'preflight' -Logs ".pipeline/logs/$h2") "^not ready: someone integrates by hand \($h1"
    'skipped' | Add-Content $Pipe2.History; $null = New-Item "$($Pipe2.Logs)/$h2/ENDED"; Has2 "by hand: that one's history line doesn't end the first" (Get-HandRun $Pipe2) $h1
    $null = New-Item "$($Pipe2.Logs)/$h1/ENDED"; Check 'by hand: ENDED does' "$(Get-HandRun $Pipe2)" ''
    Remove-Item "$($Pipe2.Logs)/$h1/ENDED"; (Get-Item "$($Pipe2.Logs)/$h1").LastWriteTime = (Get-Date).AddMinutes(-30); Check 'by hand: so do ten quiet minutes' "$(Get-HandRun $Pipe2)" ''
    if ($IsWindows) {
        'Start-Sleep 120' | Set-Content "$C/integration-suite.ps1"; $quiet = Start-Process pwsh -PassThru -WindowStyle Hidden -ArgumentList '-NoProfile', '-File', "$C/integration-suite.ps1", '-LogDir', ".pipeline/logs/$h1/suite", '-Base', 'x'
        try { Has2 'by hand: but not while its checks still run' (Get-HandRun $Pipe2) "checks still run \($h1\)" } finally { $quiet.Kill(); $quiet.WaitForExit() }
    }
    Remove-Item "$($Pipe2.Logs)/$h1", "$($Pipe2.Logs)/$h2" -Recurse

    # What a worktree has that nothing else has: a copied file only counts as a copy while it is one.
    $wt = "$C/wt"; $null = G2 worktree add --detach $wt; "*.env`nlocal/`nbuild/`nkey.jks" | Set-Content "$C/r/.git/info/exclude"
    $Pipe2.Settings.worktrees.copy = @('a.env', 'local/', 'key.jks'); $null = New-Item -ItemType Directory "$C/r/local", "$wt/local", "$wt/build"
    foreach ($d in "$C/r", $wt) { 'KEY=1' | Set-Content "$d/a.env"; 'x' | Set-Content "$d/local/x" }; 'o' | Set-Content "$wt/build/o"
    Check 'cleanup: copies and build output can go' "$(Get-OddIgnored $Pipe2 $wt)" ''
    'KEY=2' | Set-Content "$wt/a.env"; Check 'cleanup: a copy that was changed cannot' "$(Get-OddIgnored $Pipe2 $wt)" 'a.env'; 'KEY=1' | Set-Content "$wt/a.env"
    'y' | Set-Content "$wt/local/y"; Check 'cleanup: nor a copied folder with something new' "$(Get-OddIgnored $Pipe2 $wt)" 'local/'; Remove-Item "$wt/local/y"
    'k' | Set-Content "$wt/key.jks"; Check "cleanup: nor a copy whose original is gone" "$(Get-OddIgnored $Pipe2 $wt)" 'key.jks'
    $null = G2 worktree remove --force $wt; Remove-Item "$C/r/a.env", "$C/r/local", "$C/r/.git/info/exclude" -Recurse

    # Three attempts at one branch, each with something new. The second failure reverts the first attempt's return too.
    $null = G2 switch feat
    foreach ($i in 1..4) {
        $null = G2 switch feat; Commit2 "f$i.txt" "$i" "Attempt $i"; $null = G2 switch main; $back = @()
        foreach ($r in ((P2 'reverts' feat) -split ' ' | Where-Object { $_ })) { $null = G2 revert --no-edit $r; if ($c2) { throw 'a reapply conflicts' }; $back = @("$(G2 rev-parse HEAD)") + $back }
        $null = G2 merge --no-ff feat -m "Integrate feat (ready $(G2 rev-parse --short=7 feat))"; $has = @(G2 ls-tree --name-only HEAD | Where-Object { $_ -match '^f' }) -join ' '
        Check "reverts: attempt $i has all of the branch" $has (@(G2 ls-tree --name-only feat | Where-Object { $_ -match '^f' }) -join ' ')
        $null = G2 revert -m 1 HEAD --no-edit; foreach ($r in $back) { $null = G2 revert --no-edit $r }
    }
    Check 'reverts: not a branch whose name only starts the same' (P2 'reverts' fea) ''
    $null = G2 push origin main

    Check 'versions: none yet' (P2 'bump-version' -DryRun) '0.0.1 - -'
    $null = G2 tag v2.1; Check 'versions: a tag that is no version stops it' "$((P2 'bump-version' -DryRun) -match "v2\.1 isn't vX\.Y\.Z") $c2" 'True 1'
    Check 'versions: and so does the look before a run' ("$(Get-NotReadyReason $Pipe2)" -match "v2\.1 isn't vX")
    $null = G2 tag v2.3.0; Commit2 'b.txt' '1' 'More'; $null = G2 tag v2.4.0-beta.1; $null = G2 push origin main
    Check 'versions: the newest that is one counts' "$(P2 'bump-version' -DryRun) $(Get-LatestTag $Pipe2)" '2.3.1 - - v2.3.0'
    $null = G2 tag v2.3.1 feat; Check 'versions: one tagged on another branch is not used again' (P2 'bump-version' -DryRun) '2.3.2 - -'

    $null = G2 mv a.txt "docs/r$([char]0xE9)sum$([char]0xE9).md"; $null = G2 commit -m 'A name that is not plain ASCII'
    Push-Location "$C/r"; try { . (Join-Path $S 'suite-map.ps1'); $reach = @(Get-Reach $Pipe2 'HEAD~1' | Where-Object { $_.File -like 'docs/*' }) } finally { Pop-Location }
    Check 'a path with an accent is read as it is' "$($reach.Known) $($reach.File)" "True docs/r$([char]0xE9)sum$([char]0xE9).md"
    Check 'and the level reads it too' ((P2 'release-level' -Base 'HEAD~1' -NoCadence) -match '^point')

    # setup: which remote, and what a second run writes.
    function Setup2 { $o = @(& pwsh -NoProfile -File "$S/setup.ps1" -Project "$C/r" @args 2>&1 | ForEach-Object { "$_" }); $script:c2 = $LASTEXITCODE; $o -join "`n" }
    Remove-Item "$C/r/.claude/pipeline.json"; $null = G2 remote add acme "$C/other.git"
    Has2 "setup: the trunk's own remote, not the first by name" (Setup2 -Parts integrate) 'trunk: main   remote: origin '
    $null = G2 config --unset branch.main.remote; Has2 'setup: then origin' (Setup2 -Parts integrate) 'remote: origin '
    $null = G2 remote rename origin zeta; Has2 'setup: then the first' (Setup2 -Parts integrate) 'remote: acme '
    $null = G2 config branch.main.remote zeta; Has2 'setup: the upstream wins over both' (Setup2 -Parts integrate) 'remote: zeta '
    $null = G2 branch develop; '{ "parts": ["worker"], "trunk": "develop", "remote": "zeta" }' | Set-Content "$C/r/.claude/pipeline.json"
    $said = Setup2; Check 'setup: a second run keeps the trunk the file names' "$($said -match 'trunk: develop   remote: zeta') $($said -match 'origin/main|zeta/main')" 'True False'
    '{ bad' | Set-Content "$C/r/.claude/pipeline.json"; $said = Setup2 -Uninstall -Apply
    Check 'uninstall: refused while the settings cannot be read' "$c2 $($said -match "Can't take it out") $($said -match 'stop:') $(Test-Path "$C/r/.claude/pipeline.json")" '78 True False True'
} finally { Remove-Item $C -Recurse -Force }

# ---- starting a task's program: exactly one afterwards ----
$me = Get-Process -Id $PID
function Try-Start([scriptblock]$state, [scriptblock]$process, [int]$seconds = 5) { $script:tick = 0; $script:starts = 0; $r = Start-Once $state $process { $script:starts++; $script:startedAt = $script:tick } $seconds; "$($r.Ok) $script:starts $($r.Text)" }
Check 'start: waits for an old one whose task has ended' "$(Try-Start { 'Ready' } { if (++$script:tick -le 3 -or $script:starts) { $me } }) $script:startedAt" "True 1 started (pid $PID) 4"
Check 'start: and for a task that outlives its program' "$(Try-Start { if (++$script:tick -le 3) { 'Running' } else { 'Ready' } } { if ($script:starts) { $me } }) $script:startedAt" "True 1 started (pid $PID) 4"
Has2 'start: one that runs is left alone' (Try-Start { 'Running' } { $me }) '^True 0 already running'
Has2 'start: one started another way is not doubled' (Try-Start { 'Ready' } { $me } 1) '^False 0 NOT STARTED: .*still runs'
Has2 'start: one that never comes up is said' (Try-Start { 'Ready' } { } 1) '^False 1 NOT RUNNING'

# ---- the runbook uses the scripts the tests try ----
$book = Get-Content (Join-Path $S '../../integrate/SKILL.md') -Raw
Check 'runbook: the trunk is pushed by the script, both times' "$([regex]::Matches($book, 'PIPE push -Base').Count) $($book -cmatch 'git push[^`\n]* TRUNK')" '2 False'
Check 'runbook: preflight names its folder, before and after the fetch' "$([regex]::Matches($book, 'PIPE preflight -Logs').Count) $([regex]::Matches($book, 'PIPE preflight(?! -Logs)').Count)" '2 0'
Check 'runbook: a run says when it is over, and picks no odd name' "$($book -match 'touch "\$LOGS/ENDED"') $($book -match 'grep -E ''/ready/\[A-Za-z0-9\]')" 'True True'

# ---- settings ----
$d = Get-DefaultSettings
Check 'the defaults are valid' @(Test-Settings $d).Count 0
Check 'nothing outward is on by default' "$($d.release.enabled)$($d.drive.enabled)$($d.prerelease.enabled)$($d.watcher.autostart)$($d.watcher.remoteControl)" 'FalseFalseFalseFalseFalse'
Check 'the narrow Drive scope is the default' $d.drive.scope 'file'
$m = Merge-Settings $d @{ watcher = @{ poll = 5 }; parts = @('worker', 'integrate') }
Check 'a table merges, a list is replaced' "$($m.watcher.poll) $($m.watcher.fixers) $($m.parts -join '+')" '5 2 worker+integrate'
Check 'and the defaults are left alone' $d.watcher.poll 60
function Bad($over) { @(Test-Settings (Merge-Settings (Get-DefaultSettings) $over)) -join '; ' }
Check 'an unknown name' (Bad @{ realease = 1 }) "'realease' is not a setting"
Check 'an unknown name in a table' (Bad @{ watcher = @{ pol = 1 } }) "'watcher.pol' is not a setting"
Check 'a rule for a check that is not there' (Bad @{ suite = @{ rules = @(@{ match = 'x'; checks = @('nope') }) } }) "suite rule 'x' names a check that isn't there: nope"
Check 'a run with no time' (Bad @{ watcher = @{ runMinutes = 0 } }) 'watcher.runMinutes must be a number of minutes above 0'
Check 'a broken pattern' ((Bad @{ suite = @{ rules = @(@{ match = '(' }) } }) -match 'not a valid pattern')
function BadSuite($checks, $rules = @()) { Bad @{ suite = @{ checks = @($checks); rules = @($rules) } } }
$core = @{ name = 'walk'; run = 'x'; layer = 'core' }; $sync = @{ name = 'sync'; run = 'x'; layer = 'feature' }; $unit = @{ name = 'unit'; run = 'x' }
Check 'layers: a good set' (BadSuite @($unit, $core, $sync, @{ name = 'backup'; layer = 'feature'; in = 'walk' }) @(@{ match = 'x'; checks = @('unit'); suites = @('sync', 'backup'); app = $true }, @{ match = 'y'; suites = 'all'; app = $true })) ''
Check 'layers: a layer that is none' ((BadSuite @(@{ name = 'a'; run = 'x'; layer = 'deep' })) -match 'layer is core, feature or super')
Check 'layers: a rule for a suite that is not there' (BadSuite $sync @{ match = 'x'; suites = @('snyc'); app = $true }) "suite rule 'x' names a feature suite that isn't there: snyc"
Check 'layers: a rule for the app must say its suites' ((BadSuite $sync @{ match = 'x'; app = $true }) -match 'must say its suites')
Check 'layers: a device test is not a plain check' ((BadSuite $core @{ match = 'x'; checks = @('walk') }) -match 'goes by suites, not checks')
Check 'layers: a part of a check that is not a core one' ((BadSuite @($unit, @{ name = 'b'; layer = 'feature'; in = 'unit' })) -match 'names a core check')
Check 'a priority that is none' (BadSuite @{ name = 'a'; run = 'x'; priority = 'low' }) "check 'a': priority is idle, or left out"
Check 'a typo in a check' (BadSuite @{ name = 'a'; run = 'x'; levels = @('minor') }) "check 'a': 'levels' is not a setting"
Check 'a typo in a rule' (BadSuite $unit @{ match = 'x'; chekcs = @('unit') }) "suite rule 'x': 'chekcs' is not a setting"
Check 'a watcher with no coordinator' (Bad @{ parts = @('worker', 'watcher') }) 'the watcher needs the integrate part'

# ---- versions ----
Check 'point' (Step-Version '1.2.3') '1.2.4'; Check 'minor' (Step-Version '1.2.3' 'minor') '1.3.0'; Check 'major' (Step-Version '1.2.3' 'major') '2.0.0'
foreach ($end in "`n", "`r`n") { Check "a version line that ends in $($end.Length) character(s)" (Get-VersionPattern '^version={version}$').Match("a${end}version=1.2.3${end}b").Groups['version'].Value '1.2.3' }
Check 'one project in two folders has two names' ((Get-ShortHash 'c:\a') -ne (Get-ShortHash 'c:\b'))

# ---- a repository: levels, the plan, trailers, cleanup ----
$T = Join-Path ([IO.Path]::GetTempPath()) "pipeline-parts-$([guid]::NewGuid().ToString('N').Substring(0, 6))"; New-Item -ItemType Directory -Force "$T/r/.claude" | Out-Null
$saved = $env:CLAUDE_CONFIG_DIR; $env:CLAUDE_CONFIG_DIR = "$T/config"; Push-Location "$T/r"
try {
    function G { $o = @(git -c user.name=t -c user.email=t@localhost -c core.autocrlf=false @args 2>&1 | ForEach-Object { "$_" }); if ($LASTEXITCODE) { throw "$args`: $o" }; $o }
    $null = G init -b main
    @{ parts = @('worker', 'integrate'); version = @{ file = 'v.json'; pattern = '^\s*"version"\s*:\s*"{version}"'; code = '^\s*"build"\s*:\s*{code}' }
        release = @{ enabled = $true }; trailers = @(@{ paths = @('src/ai'); trailer = 'Sim'; why = 'it changes the prompt'; pass = '^(full|short|not needed)'; owed = '^short' })
        suite = @{ checks = @(@{ name = 'unit'; run = 'exit 0' }, @{ name = 'lint'; run = 'exit 0'; always = $true }, @{ name = 'sign'; run = 'exit 7'; on = 'release'; infra = 'any' }, @{ name = 'long'; run = 'exit 0'; layer = 'super' })
            rules = @(@{ match = '^src/.*\.md$'; checks = @('unit'); app = $true }, @{ match = '^src/'; checks = @('unit', 'sign'); app = $true }, @{ match = '^test/'; checks = @('unit'); app = $false }) }
        levels = @{ major = @(@{ match = '^src/wire'; lines = '^[-+].*VERSION'; why = 'the wire format' }); minor = @(@{ match = '^data/'; added = $true; why = 'a data format' }, @{ match = '^src/lang/'; count = 2; why = 'two languages' })
            screens = '^src/ui/.*'; lines = 100; files = 5; cadence = 10 }
    } | ConvertTo-Json -Depth 8 | Set-Content .claude/pipeline.json
    "{`n  `"version`": `"1.4.2`",`n  `"build`": 41`n}" | Set-Content v.json
    New-Item -ItemType Directory -Force src, docs, test, data | Out-Null; "VERSION = 1`nother" | Set-Content src/wire.txt; 'x' | Set-Content src/a.txt
    '.pipeline/', 'build/', 'secret.txt' | Set-Content .gitignore
    $null = G add -A; $null = G commit -m start; $start = "$(G rev-parse HEAD)"
    # Makes the files given, commits, runs the check, and goes back.
    function With($files, [scriptblock]$check, [string]$message = 'x') {
        foreach ($f in $files.Keys) { New-Item -ItemType Directory -Force (Split-Path "./$f") | Out-Null; $files[$f] | Set-Content $f }
        $null = G add -A; $null = G commit -m $message; & $check; $null = G checkout -q -B main $start; $null = G clean -fdq -e .pipeline
    }
    function Level([string[]]$more = @()) { (& pwsh -NoProfile -File "$S/release-level.ps1" -Base $start @more)[0] }
    With @{ 'src/b.txt' = '1' } { Check 'level: a small change' (Level) 'point' }
    With @{ 'src/wire.txt' = "VERSION = 2`nother" } { Check 'level: the format version changed' (Level) 'major' }
    With @{ 'src/wire.txt' = "VERSION = 1`nelse" } { Check 'level: only another line of it did' (Level) 'point' }
    With @{ 'data/2.json' = '{}' } { Check 'level: a new data file' (Level) 'minor' }
    With @{ 'src/lang/de.txt' = 'x' } { Check 'level: one of the two it takes' (Level) 'point' }
    With @{ 'src/lang/de.txt' = 'x'; 'src/lang/fr.txt' = 'x' } { Check 'level: both' (Level) 'minor' }
    With @{ 'src/ui/a.txt' = 'x'; 'src/ui/b.txt' = 'x' } { Check 'level: two new screens' (Level) 'minor' }
    $work = "$T/work"; New-Item -ItemType Directory -Force $work | Out-Null
    function Say($branch, $level) { @{ branch = $branch; level = $level } | ConvertTo-Json | Set-Content "$work/$branch.json" }
    Say a point; Say b minor
    With @{ 'src/big.txt' = (1..150 -join "`n") } {
        Check 'level: many lines' (Level) 'minor'
        Check "level: the owner's point lowers a big one" (Level '-Branches', 'a', '-WorkDir', $work) 'point'
        Check 'level: not when another branch is not marked' (Level '-Branches', 'a,c', '-WorkDir', $work) 'minor'
    }
    With @{ 'data/2.json' = '{}' } { Check 'level: point never lowers a rule' (Level '-Branches', 'a', '-WorkDir', $work) 'minor' }
    With @{ 'src/b.txt' = '1' } { Check "level: the owner's minor raises it" (Level '-Branches', 'a,b', '-WorkDir', $work) 'minor' }

    function Plan { & pwsh -NoProfile -File "$S/integration-suite.ps1" -LogDir "$T/s" -Base $start -PlanOnly | Out-Null; "$((Get-Content "$T/s/PLAN.txt")[0] -replace ' \[[^\]]*\]') / $(Get-Content "$T/s/RELEASE.txt")" }
    With @{ 'docs/x.html' = '1'; 'README.md' = '1' } { Check 'plan: documents run nothing' (Plan) 'checks: none / no' }
    With @{ 'src/prompt.md' = '1' } { Check 'plan: a document the app reads is the app' (Plan) 'checks: unit, lint / yes' }
    With @{ 'test/x.txt' = '1' } { Check 'plan: tests only, and the check that always runs' (Plan) 'checks: unit, lint / no' }
    With @{ 'brand/new.txt' = '1' } { Check 'plan: an unknown path runs everything' (Plan) 'checks: unit, lint, sign / yes' }
    With @{ 'src/b.txt' = '1' } {
        & pwsh -NoProfile -File "$S/integration-suite.ps1" -LogDir "$T/s" -Base $start | Out-Null; Check 'suite: a check only for releases is left out' $LASTEXITCODE 0
        & pwsh -NoProfile -File "$S/integration-suite.ps1" -LogDir "$T/s" -Base $start -Release -Level point | Out-Null; Check "suite: a check that is always the machine's fault" $LASTEXITCODE 2
        Check 'suite: and its name is written down' (Get-Content "$T/s/FAILED.txt")[0] 'step: sign'
    }
    . (Join-Path $S 'run-bounded.ps1')
    foreach ($c in @(@('exit 3', 3), @('no-such-command-here', 1), @('pwsh -NoProfile -Command "exit 4" && pwsh -NoProfile -Command "exit 0"', 4), @('pwsh -NoProfile -Command "exit 0" && pwsh -NoProfile -Command "exit 0"', 0), @("throw 'x'", 1))) { Check "a command line: $($c[0])" (Invoke-CommandLine $c[0] $T "$T/c.log" 1) $c[1] }
    Check 'a command that hangs is stopped' (Invoke-CommandLine 'Start-Sleep 60' $T "$T/c.log" 0.05) 124

    # ---- the device tests: which release runs which ----
    New-Item -ItemType Directory -Force "$T/l/.claude", "$T/l/src/sync", "$T/l/src/state" | Out-Null; Push-Location "$T/l"
    try {
        $walk = "Add-Content '$T/ran.txt' `"core `$env:PIPELINE_TESTS [`$env:PIPELINE_SUITES]`""
        $app = { param($match, $suites, $why, $hand) $r = @{ match = $match; checks = @('unit'); suites = $suites; app = $true; why = $why }; if ($hand) { $r.byHand = $hand }; $r }
        @{ parts = @('worker', 'integrate', 'watcher'); release = @{ enabled = $true }
            suite = @{ checks = @(@{ name = 'big'; layer = 'super'; run = "Add-Content '$T/ran.txt' big" }, @{ name = 'sync'; layer = 'feature'; run = "Add-Content '$T/ran.txt' sync" },
                    @{ name = 'photos'; layer = 'feature'; in = 'walk' }, @{ name = 'walk'; layer = 'core'; run = $walk; infra = @(2) }, @{ name = 'unit'; run = "Add-Content '$T/ran.txt' unit" })
                rules = @((& $app '^src/sync/' @('sync') 'sync'), (& $app '^src/photos/' @('photos') 'photos'), (& $app '^src/state/' 'all' 'what every screen reads'),
                    (& $app '^data/' 'super' 'stored data'), (& $app '^src/watch/' @() 'the watch app' 'the watch app (tools/watch)'), (& $app '^src/ui/' @() 'one screen'), @{ match = '^test/'; checks = @('unit'); app = $false }) }
        } | ConvertTo-Json -Depth 8 | Set-Content .claude/pipeline.json
        'x' | Set-Content src/a.txt; 'one', 'two', 'three', 'four' | Set-Content src/sync/old.txt; '.pipeline/' | Set-Content .gitignore
        $null = G init -b main; $null = G add -A; $null = G commit -m start; $start = "$(G rev-parse HEAD)"
        function Tests([string]$level = 'minor') { $script:said = @(& pwsh -NoProfile -File "$S/release-tests.ps1" -Base $start -Level $level); "$($said[0] -replace '^tests: ') / $($said[1] -replace '^suites: ')" }
        With @{ 'src/ui/a.txt' = '1'; 'README.md' = '1'; 'test/a.txt' = '1' } {
            Check 'tests: one screen, a document and a test' (Tests) 'core / none'
            Check 'tests: and what that leaves out' $said[3] 'NOT TESTED: big, sync, photos'
            Check 'level: one screen can be a point' (Level) 'point'; Check 'tests: a point' (Tests 'point') 'point / none'
            Check 'tests: a point leaves everything out' $said[3] 'NOT TESTED: big, sync, photos, walk (the core test)'
            Check 'tests: a major' (Tests 'major') 'super / sync, photos'; Check 'tests: a major leaves nothing out' $said[3] 'NOT TESTED: nothing that has a test here'
        }
        With @{ 'src/sync/new.txt' = '1'; 'src/ui/a.txt' = '1' } { Check 'tests: chosen from the changed files' (Tests) 'core / sync'; Has2 'tests: with the file that called for it' $said[2] 'src/sync/new\.txt can reach'; Check 'level: it can still be a point' (Level) 'point'; Check 'tests: and then runs none' (Tests 'point') 'point / none'; Has2 'tests: which it says' $said[3] 'NOT TESTED: .*sync' }
        With @{ 'src/state/a.txt' = '1' } { Check 'tests: what the whole app shares' (Tests) 'core / sync, photos' }
        With @{ 'data/a.txt' = '1' } { Check 'tests: a rule for everything' (Tests) 'super / sync, photos'; Has2 'tests: with its reason' $said[2] 'stored data changed: data/a\.txt'; Check 'level: which is no point' (Level) 'minor' }
        With @{ 'src/watch/a.txt' = '1' } { $null = Tests; Has2 'tests: what only a person tests' $said[3] 'the watch app \(tools/watch\) \(run by hand\)' }
        With @{ 'src/wallet/a.txt' = '1'; 'src/ui/a.txt' = '1' } {
            Check 'tests: a path with no rule runs every feature suite' (Tests) 'core / sync, photos'; Has2 'tests: with the reason' $said[2] 'every suite, for a path with no rule: src/wallet/a\.txt'
            Check 'tests: but not the super-suite' $said[3] 'NOT TESTED: big'; Check 'tests: and is named' $said[4] 'NO RULE in .claude/pipeline.json for: src/wallet/a.txt'
            Check 'level: it can be a point' (Level) 'point'; Check 'tests: a point runs none' (Tests 'point') 'point / none'; Has2 'tests: and still names it' $said[4] 'NO RULE .*wallet'
            Check 'tests: a major names it too' $(Tests 'major'; $said[4]) 'super / sync, photos NO RULE in .claude/pipeline.json for: src/wallet/a.txt'
            Remove-Item "$T/ran.txt" -ErrorAction SilentlyContinue
            & pwsh -NoProfile -File "$S/integration-suite.ps1" -LogDir "$T/l1" -Base $start -Release -Level major | Out-Null
            Check 'suite: everything ran, the quick one first' "$LASTEXITCODE $((Get-Content "$T/ran.txt") -join ', ')" '0 unit, core super [sync,photos], sync, big'
            Check 'suite: and only then is it called that' (Get-Content "$T/l1/TESTS.txt" -Tail 1) 'passed: the super-suite'
        }
        New-Item -ItemType Directory -Force moved | Out-Null
        $null = G mv src/sync/old.txt moved/new.txt; $null = G commit -m move; Has2 'tests: a file that moved away counts too' $(Tests; $said[2]) 'moved/new\.txt'; Check 'its old place as well' @((& pwsh -NoProfile -File "$S/integration-suite.ps1" -LogDir "$T/l2" -Base $start -PlanOnly) -match '^src/sync/old').Count 1; $null = G checkout -q -B main $start
        With @{ 'src/photos/a.txt' = '1' } {
            Remove-Item "$T/ran.txt" -ErrorAction SilentlyContinue
            & pwsh -NoProfile -File "$S/integration-suite.ps1" -LogDir "$T/l3" -Base $start -Release -Level minor | Out-Null
            Check "suite: a part of the core test's own command" "$LASTEXITCODE $((Get-Content "$T/ran.txt") -join ', ')" '0 unit, core core [photos]'
            Check 'suite: a part is never called the whole' (Get-Content "$T/l3/TESTS.txt" -Tail 1) 'passed: the core test, and the suites photos'
            function Tool([string]$name) { "$(& pwsh -NoProfile -File "$S/$name.ps1" @args)" }
            Check 'super-suite: none yet' (Tool 'release-tests' '-Last') 'the super-suite has not passed yet'
            Has2 'super-suite: asked for' (& pwsh -NoProfile -File "$S/work.ps1" super 6>&1 | ForEach-Object { "$_" }) 'The next release runs the super-suite'
            Check 'super-suite: then even a point runs it' (Tests 'point') 'super / sync, photos'
            Has2 'super-suite: a part is not recorded' (Tool 'release-tests' '-Passed' '-LogDir' "$T/l3") 'nothing to record'; Check 'super-suite: and the request stands' (Test-Path .pipeline/state/super-asked)
            Has2 'super-suite: the whole is' (Tool 'release-tests' '-Passed' '-LogDir' "$T/l1") '^Recorded'; Check 'super-suite: and the request is met' (Test-Path .pipeline/state/super-asked) 'False'
            Has2 'super-suite: when it last passed' (Tool 'release-tests' '-Last') 'last passed on v0\.0\.0, today'
        }

        # ---- a run that got too little of the computer ----
        . (Join-Path $S 'busy.ps1'); $m = "$T/busy.json"; $tries = @{}; $now = Get-Date
        Check "busy: the machine's fault on a calm computer counts" (Test-FreeRetry $tries 'a' 'infra' $false) 'False'
        Check "busy: the change's fault counts, busy or not" (Test-FreeRetry $tries 'a' 'reverted' $true) 'False'
        Check 'busy: three runs do not count, the fourth does' ((1..4 | ForEach-Object { Test-FreeRetry $tries 'a' 'infra' $true }) -join ' ') 'True True True False'
        Check 'busy: each commit has its own three' (Test-FreeRetry $tries 'b' 'infra' $true)
        Check 'busy: no mark, no look' "$(Get-BusyHold $m { throw 'asked' })" ''
        Set-BusyMark $m 'no processor' $now; $hold = { param($busy, $at = $now) [bool](Get-BusyHold $m ([scriptblock]::Create("`$$busy")) $at) }
        Check 'busy: waits; one calm look is not enough; busy again starts over; two are' "$(& $hold true) $(& $hold false) $(& $hold true) $(& $hold false) $(& $hold false) $(Test-Path $m)" 'True True True True False False'
        Set-BusyMark $m 'x' $now; Check 'busy: six hours at most' "$(& $hold true $now.AddHours(5.9)) $(& $hold true $now.AddHours(6.1))" 'True False'
        Set-BusyMark $m 'x' $now; Check 'busy: a mark from before this run is not its own' "$(Test-BusyMark $m $now.AddSeconds(-5)) $(Test-BusyMark $m $now.AddSeconds(5))" 'True False'
        Check 'busy: this computer can be read' "$(Test-ComputerBusy -1 0) $(Test-ComputerBusy 1000 0) $(Test-ComputerBusy 1000 1000000)" 'True False True'

        # The check says so itself, and only an infra code makes it the computer's fault.
        $starve = { param($code) $f = Get-Content .claude/pipeline.json -Raw | ConvertFrom-Json -AsHashtable; ($f.suite.checks | Where-Object { $_.name -eq 'walk' }).run = "Set-Content `$env:PIPELINE_BUSY 'the phones waited 60%'; exit $code"; $f | ConvertTo-Json -Depth 8 | Set-Content .claude/pipeline.json }
        $key = (Get-Pipeline).Key; $mark = '.pipeline/state/busy.json'
        function Starved([int]$code, [string]$held) { & $starve $code; $env:APP_PIPELINE_LOCK_HELD = $held; try { & pwsh -NoProfile -File "$S/integration-suite.ps1" -LogDir "$T/l4" -Base $start -Release -Level minor | Out-Null; "$LASTEXITCODE $(Test-Path $mark)" } finally { $env:APP_PIPELINE_LOCK_HELD = $null } }
        With @{ 'src/ui/a.txt' = '1' } {
            Check 'suite: a crash on a busy computer is the change''s fault' (Starved 1 $key) '1 False'
            Check 'suite: a run outside the watcher does not hold the queue' (Starved 2 '') '2 False'
            Check 'suite: the computer''s fault, marked for the watcher' (Starved 2 $key) '2 True'; Has2 'suite: with the reason' (Get-Content "$T/l4/FAILED.txt") 'why: exit code 2: the phones waited 60%'
            $null = G checkout -- .
        }

        # ---- a worker's device test makes way ----
        function Yield([string]$run) { $o = & pwsh -NoProfile -File "$S/yield.ps1" -Run $run -Cleanup "Set-Content '$T/clean.txt' x" -Every 0.3; $c = $LASTEXITCODE; "$c $("$o" -replace '[:.].*') $(Test-Path "$T/clean.txt")"; Remove-Item "$T/clean.txt" -ErrorAction SilentlyContinue }
        Check 'yield: the command''s own exit code, and its cleanup' (Yield 'exit 5') '5  True'
        New-Item -ItemType Directory -Force .pipeline/logs | Out-Null; $run = "$T/l/.pipeline/logs/integrate-$((Get-Date).ToUniversalTime().ToString('yyyyMMddTHHmmssZ'))"
        Check 'yield: stops when an integration starts' (Yield "New-Item -ItemType Directory '$run' | Out-Null; Start-Sleep 60; Set-Content '$T/late.txt' x") '2 MADE WAY True'
        Check 'yield: does not start beside one' (Yield "Set-Content '$T/late.txt' x") '2 NOT STARTED False'; Check 'yield: and what it stopped is gone' (Test-Path "$T/late.txt") 'False'
        $null = New-Item "$run/ENDED"; Check 'yield: once that one has ended, it may' (Yield 'exit 0') '0  True'
    } finally { Pop-Location }
    $start = "$(G rev-parse HEAD)"

    function Trailer { $o = & pwsh -NoProfile -File "$S/trailers.ps1" -From $start -Ready HEAD; "$LASTEXITCODE $("$o" -replace ':.*')" }
    With @{ 'src/b.txt' = '1' } { Check 'trailers: not needed' (Trailer) '0 ' }
    With @{ 'src/ai/p.txt' = '1' } { Check 'trailers: missing' (Trailer) '1 missing' }
    With @{ 'src/ai/p.txt' = '1' } { Check 'trailers: there' (Trailer) '0 ok' } "x`n`nSim: full, 3 runs"
    With @{ 'src/ai/p.txt' = '1' } { Check 'trailers: good for now' (Trailer) '0 owed' } "x`n`nSim: short"
    With @{ 'src/ai/p.txt' = '1' } { Check 'trailers: not an answer' (Trailer) '1 missing' } "x`n`nSim: later"

    Check 'bump: prints what it would write' (& pwsh -NoProfile -File "$S/bump-version.ps1" -Level minor -DryRun) '1.5.0 42 v.json'; Check 'bump: and writes nothing' "$(G status --porcelain)" ''
    $null = & pwsh -NoProfile -File "$S/bump-version.ps1"; Check 'bump: only those two lines change' "$(G diff --shortstat)" ' 1 file changed, 2 insertions(+), 2 deletions(-)'
    '{ "version": "1.0.0" }', '  "version": "2.0.0"', '  "build": 7' | Set-Content v.json; & pwsh -NoProfile -File "$S/bump-version.ps1" 2>&1 | Out-Null; Check 'bump: a second version line is not written over' "$((Get-Content v.json)[1])" '  "version": "2.0.1"'
    '  "version": "1.0.0"', '  "version": "2.0.0"' | Set-Content v.json; & pwsh -NoProfile -File "$S/bump-version.ps1" 2>&1 | Out-Null; Check 'bump: two that fit stop it' "$LASTEXITCODE $((Get-Content v.json)[0])" '1   "version": "1.0.0"'
    $null = G checkout -- v.json

    # Worktree cleanup: every reason to leave one alone.
    $null = G worktree add -b old .claude/worktrees/old; $wt = (Resolve-Path .claude/worktrees/old).Path
    $rows = { param($archived, $live, $hours) , @(@{ sessionId = 's'; title = 'worker: old'; cwd = $wt; isArchived = $archived; live = $live; lastActivityAt = (Get-Date).AddHours(-$hours).ToString('o') }) | ConvertTo-Json -AsArray | Set-Content "$T/rows.json" }
    function Reap([switch]$Remove) { "$(& pwsh -NoProfile -File "$S/reap-worktrees.ps1" -SessionsFile "$T/rows.json" $(if ($Remove) { '-Remove' }))" }
    & $rows $false $false 48; Check 'reap: not archived' ((Reap) -match 'not archived')
    & $rows $true $false 2; Check 'reap: archived two hours ago' ((Reap) -match 'was active 2')
    & $rows $true $false 48; 'x' | Set-Content "$wt/new.txt"; Check 'reap: an untracked file' ((Reap) -match 'untracked'); Remove-Item "$wt/new.txt"
    'x' | Set-Content "$wt/secret.txt"; Check 'reap: an ignored file nobody can make again' ((Reap) -match "aren't known to be regenerable"); Remove-Item "$wt/secret.txt"
    # The same after a merge, where the branch is in the trunk and nobody is asked.
    function Remove2 { "$(& pwsh -NoProfile -File "$S/remove-worktree.ps1" old)" }
    New-Item -ItemType Directory -Force "$wt/.pipeline/logs" | Out-Null; 'x' | Set-Content "$wt/.pipeline/logs/try.log"; Check "the pipeline's own logs in it don't count" "$(Get-OddIgnored (Get-Pipeline) $wt)" ''
    'x' | Set-Content "$wt/secret.txt"; Check 'a merged worktree with an ignored file is kept' "$((Remove2) -match 'only copy \(secret\.txt\)') $(Test-Path "$wt/secret.txt")" 'True True'; Remove-Item "$wt/secret.txt"
    New-Item -ItemType Directory "$wt/build" | Out-Null; 'x' | Set-Content "$wt/build/o"; Check 'reap: a dry run says so and removes nothing' ((Reap) -match 'would reap' -and (Test-Path $wt))
    $null = Reap -Remove; Check 'reap: removed, with its branch' "$(Test-Path $wt)$(G branch --list old)" 'False'

    # ---- uploads and pre-releases: the names, and which files move ----
    $Pipe = Get-Pipeline
    . (Join-Path $S 'prerelease-plan.ps1')
    $files = @(@{ id = 1; name = 'app-1.4.1-release.zip' }, @{ id = 2; name = 'app-1.4.2-release.zip' }, @{ id = 3; name = 'app-1.4.2.1-prerelease.zip' }, @{ id = 4; name = 'app-1.4.2.2-prerelease.zip' }, @{ id = 5; name = 'notes.txt' }, @{ id = 6; name = 'app-1.4.1.3-prerelease (1).zip' })
    Check 'a release moves what is older, never its own pre-releases' ((Get-ReleaseTidyMoves '1.4.2' $files) -join ',') '1,6'
    Check 'a pre-release moves the other ones, never a release' ((Get-PrereleaseTidyMoves 'app-1.4.2.2-prerelease.zip' $files) -join ',') '3,6'
    Check 'a pre-release can take no other name' $(try { Get-PrereleaseNames '1.4.2' 1 'app-{version}-release.zip'; 'no' } catch { 'refused' }) 'refused'
    Check 'its name' (Get-PrereleaseNames '1.4.2' 3 'app-{version}-prerelease.zip').File 'app-1.4.2.3-prerelease.zip'
    Check 'its number is never used again' (Get-NextPrereleaseNumber @(@{ base = '1.4.2'; versionName = '1.4.2.4' }, @{ base = '1.4.1'; versionName = '1.4.1.9' }) '1.4.2') 5
    # The Drive upload against a stand-in for Google: no account, no network.
    . (Join-Path $S 'drive-api.ps1')
    Check 'Drive: not connected here' (Test-DriveConnected) 'False'
    Check 'Drive: the sign-in asks for its own files only' $script:DriveScope 'https://www.googleapis.com/auth/drive.file'
    'data' | Set-Content "$T/up.zip"; $md5 = (Get-FileHash "$T/up.zip" -Algorithm MD5).Hash.ToLower(); $size = (Get-Item "$T/up.zip").Length; $there = @(); $sent = 0
    function Get-DriveAccessToken { 'test' }
    function Invoke-RestMethod { param($Method, $Uri, $Headers, $ContentType, $Body, $InFile) if ($Method -eq 'Put') { $script:sent++; @{ id = 'new'; size = $size; md5Checksum = $script:answer } } else { @{ files = $script:there } } }
    function Invoke-WebRequest { @{ Headers = @{ Location = 'https://upload/session?x=1' } } }
    $script:answer = $md5; $script:there = @(); $script:sent = 0
    Check 'Drive: uploaded and checked' (Send-DriveFile "$T/up.zip" 'up.zip' 'folder').Id 'new'
    $script:there = @(@{ id = 'old'; name = 'up.zip'; size = $size; md5Checksum = $md5 }); Check 'Drive: the same file is not sent twice' "$((Send-DriveFile "$T/up.zip" 'up.zip' 'folder').Id) $script:sent" 'old 1'
    $script:there = @(); $script:answer = 'wrong'; Check 'Drive: a copy that does not match is an error' $(try { $null = Send-DriveFile "$T/up.zip" 'up.zip' 'folder'; 'no' } catch { 'refused' }) 'refused'

    # ---- the watcher's own small functions, taken from its source ----
    $ast = [Management.Automation.Language.Parser]::ParseFile("$S/watch-releases.ps1", [ref]$null, [ref]$null)
    foreach ($n in 'Get-WebAddress', 'Test-TakenName', 'Select-Queued') { . ([scriptblock]::Create($ast.Find({ $args[0] -is [Management.Automation.Language.FunctionDefinitionAst] -and $args[0].Name -eq $n }, $true).Extent.Text)) }
    foreach ($c in @(@('https://user:token@github.com/o/r.git', 'https://github.com/o/r'), @('git@github.com:o/r.git', 'https://github.com/o/r'), @('ssh://git@host/o/r', 'https://host/o/r'), @('C:/repos/r.git', ''))) { Check "links: $($c[0] -replace 'token', '***')" (Get-WebAddress $c[0]) $c[1] }
    $remote = 'origin'; $script:oddNames = @{}; function Log($x) { }
    Check 'queue: a tag wins over a branch of that name' "$((Select-Queued @('aaa refs/remotes/origin/ready/x/y', 'bbb refs/app-pipeline/ready/x/y')).Sha)" 'bbb'
    Check 'queue: names that could run something are dropped' @(Select-Queued @('aaa refs/tags/ready/a$(x)', 'aaa refs/tags/ready/-p', "aaa refs/tags/ready/a'b", 'aaa refs/tags/ready/ok-1')).Count 1
} finally { Pop-Location; $env:CLAUDE_CONFIG_DIR = $saved; Remove-Item $T -Recurse -Force -ErrorAction SilentlyContinue }
if ($script:bad) { Write-Host "$script:bad FAILED"; exit 1 }
'ALL PASSED'
