# The pipeline's rules, one at a time and fast: settings, versions, levels, the suite's plan, uploads, pre-releases, web links,
# worktree cleanup. No watcher, no network, no Claude; it runs wherever PowerShell 7 and git are.
#   pwsh -NoProfile -File tools/test-pipeline-parts.ps1
# The whole thing working together is tools/test-pipeline.ps1.
$ErrorActionPreference = 'Stop'
$S = Join-Path (Split-Path $PSScriptRoot -Parent) 'skills/pipeline/scripts'
. (Join-Path $S 'common.ps1')
$script:bad = 0
function Check([string]$name, $got, $want = $true) { if ("$got" -eq "$want") { Write-Host "ok    $name" } else { $script:bad++; Write-Host "FAIL  $name`: got '$got', want '$want'" } }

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
        suite = @{ checks = @(@{ name = 'unit'; run = 'exit 0' }, @{ name = 'lint'; run = 'exit 0'; always = $true }, @{ name = 'sign'; run = 'exit 7'; on = 'release'; infra = 'any' }, @{ name = 'long'; run = 'exit 0'; levels = @('major') })
            rules = @(@{ match = '^src/.*\.md$'; checks = @('unit'); app = $true }, @{ match = '^src/'; checks = @('unit', 'sign', 'long'); app = $true }, @{ match = '^test/'; checks = @('unit'); app = $false }) }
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
    With @{ 'brand/new.txt' = '1' } { Check 'plan: an unknown path runs everything' (Plan) 'checks: unit, lint, sign, long / yes' }
    With @{ 'src/b.txt' = '1' } {
        & pwsh -NoProfile -File "$S/integration-suite.ps1" -LogDir "$T/s" -Base $start | Out-Null; Check 'suite: a check only for releases is left out' $LASTEXITCODE 0
        & pwsh -NoProfile -File "$S/integration-suite.ps1" -LogDir "$T/s" -Base $start -Release -Level point | Out-Null; Check "suite: a check that is always the machine's fault" $LASTEXITCODE 2
        Check 'suite: and its name is written down' (Get-Content "$T/s/FAILED.txt")[0] 'step: sign'
    }
    . (Join-Path $S 'run-bounded.ps1')
    foreach ($c in @(@('exit 3', 3), @('no-such-command-here', 1), @('pwsh -NoProfile -Command "exit 4" && pwsh -NoProfile -Command "exit 0"', 4), @('pwsh -NoProfile -Command "exit 0" && pwsh -NoProfile -Command "exit 0"', 0), @("throw 'x'", 1))) { Check "a command line: $($c[0])" (Invoke-CommandLine $c[0] $T "$T/c.log" 1) $c[1] }
    Check 'a command that hangs is stopped' (Invoke-CommandLine 'Start-Sleep 60' $T "$T/c.log" 0.05) 124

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
