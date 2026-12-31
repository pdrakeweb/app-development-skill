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
        New-Item -ItemType Directory -Force .pipeline/logs | Out-Null
        Check 'yield: stops when an integration starts' (Yield "New-Item -ItemType Directory '$T/l/.pipeline/logs/integrate-1' | Out-Null; Start-Sleep 60; Set-Content '$T/late.txt' x") '2 MADE WAY True'
        Check 'yield: does not start beside one' (Yield "Set-Content '$T/late.txt' x") '2 NOT STARTED False'; Check 'yield: and what it stopped is gone' (Test-Path "$T/late.txt") 'False'
        Start-Sleep -Milliseconds 50; 'done' | Set-Content .pipeline/logs/integration-history.md; Check 'yield: once that one has written its result, it may' (Yield 'exit 0') '0  True'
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
    foreach ($n in 'Get-WebAddress', 'Select-Queued') { . ([scriptblock]::Create($ast.Find({ $args[0] -is [Management.Automation.Language.FunctionDefinitionAst] -and $args[0].Name -eq $n }, $true).Extent.Text)) }
    foreach ($c in @(@('https://user:token@github.com/o/r.git', 'https://github.com/o/r'), @('git@github.com:o/r.git', 'https://github.com/o/r'), @('ssh://git@host/o/r', 'https://host/o/r'), @('C:/repos/r.git', ''))) { Check "links: $($c[0] -replace 'token', '***')" (Get-WebAddress $c[0]) $c[1] }
    $remote = 'origin'; $script:oddNames = @{}; function Log($x) { }
    Check 'queue: a tag wins over a branch of that name' "$((Select-Queued @('aaa refs/remotes/origin/ready/x/y', 'bbb refs/app-pipeline/ready/x/y')).Sha)" 'bbb'
    Check 'queue: names that could run something are dropped' @(Select-Queued @('aaa refs/tags/ready/a$(x)', 'aaa refs/tags/ready/-p', "aaa refs/tags/ready/a'b", 'aaa refs/tags/ready/ok-1')).Count 1
} finally { Pop-Location; $env:CLAUDE_CONFIG_DIR = $saved; Remove-Item $T -Recurse -Force -ErrorAction SilentlyContinue }
if ($script:bad) { Write-Host "$script:bad FAILED"; exit 1 }
'ALL PASSED'
