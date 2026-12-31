# Rehearses skills/pipeline on throwaway repositories, each with a bare remote in the next folder and a stand-in for Claude.
#   pwsh -NoProfile -File tools/test-pipeline.ps1            everything but the sign-in tasks (Windows; 10 to 25 minutes)
#   pwsh -NoProfile -File tools/test-pipeline.ps1 -Tasks     and those: registers one named after this rehearsal, and removes it
#   pwsh -NoProfile -File tools/test-pipeline.ps1 -Hold      leaves one watcher running with work on its board, to try by hand;
#                                                            prints the address and the command that ends it
# It works in a new folder under the temporary folder, with its own home and Claude settings folder, so it can't see or touch
# a real project's sessions, state, ports or tasks.
param([switch]$Tasks, [switch]$Hold)
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent; $scripts = Join-Path $repo 'skills/pipeline/scripts'
$T = Join-Path ([IO.Path]::GetTempPath()) "pipeline-rehearsal-$([guid]::NewGuid().ToString('N').Substring(0, 6))"
New-Item -ItemType Directory -Force "$T/home/.app-pipeline", "$T/config/sessions", "$T/bin" | Out-Null
$script:bad = 0; $script:n = 0; $began = Get-Date; $started = @()
function Check([string]$name, $got, $want = $true) {
    $script:n++; if ("$got" -eq "$want") { Write-Host "ok    $name" } else { $script:bad++; Write-Host "FAIL  $name`: got '$got', want '$want'" }
}
function Has([string]$name, $text, [string]$pattern) { $script:n++; if ("$($text -join "`n")" -match $pattern) { Write-Host "ok    $name" } else { $script:bad++; Write-Host "FAIL  $name`: no /$pattern/ in: $(($text | Select-Object -Last 12) -join ' | ')" } }

# The stand-in as a real program: arguments with line breaks don't survive a .cmd file.
Copy-Item (Join-Path $PSScriptRoot 'pipeline/stand-in.ps1') "$T/bin"
@'
using System; using System.Diagnostics; using System.IO; using System.Text;
public static class C { public static int Main(string[] a) {
  Console.CancelKeyPress += (s, e) => { Environment.Exit(0); };
  var b = new StringBuilder("["); for (int i = 0; i < a.Length; i++) { if (i > 0) b.Append(','); b.Append('"'); foreach (char c in a[i]) { if (c == '"' || c == '\\' || c < ' ') b.AppendFormat("\\u{0:x4}", (int)c); else b.Append(c); } b.Append('"'); } b.Append(']');
  string dir = AppDomain.CurrentDomain.BaseDirectory, f = Path.Combine(Path.GetTempPath(), "standin-" + Guid.NewGuid().ToString("N") + ".json");
  File.WriteAllText(f, b.ToString()); Environment.SetEnvironmentVariable("STANDIN_ARGS", f);
  var p = Process.Start(new ProcessStartInfo("pwsh", "-NoProfile -File \"" + Path.Combine(dir, "stand-in.ps1") + "\"") { UseShellExecute = false }); p.WaitForExit(); File.Delete(f); return p.ExitCode; } }
'@ | Set-Content "$T/bin/c.cs"
powershell -NoProfile -Command "Add-Type -Path '$T/bin/c.cs' -OutputAssembly '$T/bin/claude.exe' -OutputType ConsoleApplication"
if (-not (Test-Path "$T/bin/claude.exe")) { throw 'could not build the stand-in' }

$saved = @{}; foreach ($k in 'USERPROFILE', 'HOME', 'CLAUDE_CONFIG_DIR', 'APP_PIPELINE_HOME', 'APP_PIPELINE_LOCK_HELD', 'APP_PIPELINE_LAUNCHED', 'CLAUDE_CODE_OAUTH_TOKEN', 'STANDIN_CRASH') { $saved[$k] = [Environment]::GetEnvironmentVariable($k) }
$env:USERPROFILE = "$T\home"; $env:HOME = "$T/home"; $env:CLAUDE_CONFIG_DIR = "$T/config"; $env:APP_PIPELINE_HOME = $scripts
foreach ($k in 'APP_PIPELINE_LOCK_HELD', 'APP_PIPELINE_LAUNCHED', 'CLAUDE_CODE_OAUTH_TOKEN', 'STANDIN_CRASH') { [Environment]::SetEnvironmentVariable($k, $null) }
"[user]`n  name = Rehearsal`n  email = rehearsal@localhost`n[init]`n  defaultBranch = main`n[core]`n  autocrlf = false`n[advice]`n  detachedHead = false" | Set-Content "$T/home/.gitconfig"

function G([string]$dir) { $out = @(git -C $dir @args 2>&1 | ForEach-Object { "$_" }); $script:code = $LASTEXITCODE; $out }
function Pipe([string]$dir) { Push-Location $dir; try { $out = @(& pwsh -NoProfile -File .claude/pipeline.ps1 @args 2>&1 | ForEach-Object { "$_" }); $script:code = $LASTEXITCODE; $out } finally { Pop-Location } }
function Setup([string]$dir) { $out = @(& pwsh -NoProfile -File "$scripts/setup.ps1" -Project $dir @args 2>&1 | ForEach-Object { "$_" }); $script:code = $LASTEXITCODE; $out }
function Edit-Settings([string]$dir, [scriptblock]$change, [string]$why) {
    $f = "$dir/.claude/pipeline.json"; $s = Get-Content $f -Raw | ConvertFrom-Json -AsHashtable; & $change $s; $s | ConvertTo-Json -Depth 8 | Set-Content $f
    $null = G $dir commit -m $why -- .claude/pipeline.json; $null = G $dir push origin main
}
# A repository, its remote, a test that fails on the word BROKEN and a device check that says when the machine is at fault.
function New-Project([string]$name) {
    $dir = "$T/$name"; New-Item -ItemType Directory -Force "$dir/src", "$dir/tools" | Out-Null
    $null = git init --bare "$T/$name.git" 2>&1; $null = git init $dir 2>&1; $null = G $dir remote add origin "$T/$name.git"
    'version=0.1.0' | Set-Content "$dir/version.txt"; "# $name" | Set-Content "$dir/CLAUDE.md"; 'one' | Set-Content "$dir/src/a.txt"; "node_modules/" | Set-Content "$dir/.gitignore"
    'if (Select-String -Path src/* -Pattern BROKEN -Quiet) { Write-Host "FAIL: src has BROKEN in it"; exit 1 }; Write-Host "3 tests passed"' | Set-Content "$dir/tools/test.ps1"
    'if (Test-Path ../device-down) { Write-Host "no device"; exit 2 }; Write-Host "device ok"' | Set-Content "$dir/tools/device.ps1"
    # A device test that says when the computer gave its devices too little.
    'if (Test-Path ../starved) { "the devices waited 60% of the time" | Set-Content $env:PIPELINE_BUSY; exit 2 }; Set-Content "$env:PIPELINE_LOGS/$($args[0]).txt" "$env:PIPELINE_LEVEL $env:PIPELINE_VERSION $env:PIPELINE_PREVIOUS"' | Set-Content "$dir/tools/walk.ps1"
    $null = G $dir add -A; $null = G $dir commit -m 'Start'; $null = G $dir push -u origin main
    $dir
}
function New-Work([string]$dir, [string]$branch, [string]$file, [string]$text, [int]$minutes = 20) {
    $wt = "$dir/.claude/worktrees/$branch"; $null = G $dir worktree add -b $branch $wt origin/main
    $null = Pipe $wt work start -Minutes $minutes -Summary "Work on $branch"
    $text | Set-Content "$wt/$file"; $null = G $wt add -A; $null = G $wt commit -m "Change $file"; $wt
}
function Queued([string]$dir) { @(G $dir ls-remote origin 'refs/tags/ready/*' | ForEach-Object { ($_ -split 'refs/tags/ready/')[1] }) -join ',' }
function Last([string]$dir, [int]$count = 1) { @(Get-Content "$dir/.pipeline/logs/integration-history.md" -Tail $count | ForEach-Object { $f = $_ -split '\s*\|\s*'; "$($f[1]) $($f[2])" }) -join '; ' }
function WaitFor([scriptblock]$test, [int]$seconds = 180) { $until = (Get-Date).AddSeconds($seconds); while ((Get-Date) -lt $until) { if (& $test) { return $true }; Start-Sleep -Milliseconds 300 }; $false }
# Not Start-Process: with a home folder that isn't the real one, a Store PowerShell started that way can't start another.
function Start-Pipe([string]$dir, [string]$command) {
    $i = [Diagnostics.ProcessStartInfo]::new('pwsh', "-NoProfile -File .claude/pipeline.ps1 $command"); $i.WorkingDirectory = $dir; $i.UseShellExecute = $false; $i.CreateNoWindow = $true
    $p = [Diagnostics.Process]::Start($i); $script:started += $p; $p
}
function Start-Watch([string]$dir) { Start-Pipe $dir 'watch' }
function Address([string]$dir) { $l = Get-Content "$dir/.pipeline/local.json" -Raw | ConvertFrom-Json; "http://127.0.0.1:$($l.board.port)/$((Get-Content "$dir/.pipeline/state/board-key.txt" -Raw).Trim())/" }

try {
    # ---- setup ----
    $A = New-Project 'alpha'
    $said = Setup $A -Parts watcher -Test 'pwsh -NoProfile -File tools/test.ps1'
    Has 'setup: shows what it would do' $said 'CREATE \.claude/pipeline\.json[\s\S]*ADD TO \.gitignore[\s\S]*ADD TO CLAUDE\.md[\s\S]*Nothing is changed yet'
    Check 'setup: and changes nothing' "$(G $A status --porcelain)$(Test-Path "$A/.pipeline")" 'False'
    $said = Setup $A -Parts watcher -Test 'pwsh -NoProfile -File tools/test.ps1' -Apply
    Check 'setup: does it' $code 0
    Check 'setup: four files' ((G $A status --porcelain -uall | ForEach-Object { $_.Substring(3) } | Sort-Object) -join ' ') '.claude/pipeline.json .claude/pipeline.ps1 .gitignore CLAUDE.md'
    $s = Get-Content "$A/.claude/pipeline.json" -Raw | ConvertFrom-Json
    Check 'setup: releases are off' $s.release.enabled 'False'
    Has 'setup: the rules are in' (Get-Content "$A/CLAUDE.md") 'work queue[\s\S]*When the release watcher reports back'
    Check 'setup: no marks left in the rules' ((Get-Content "$A/CLAUDE.md" -Raw) -match '<!-- (if|end )|\{trunk\}|\{name\}') 'False'
    $before = Get-Content "$A/CLAUDE.md" -Raw; $null = Setup $A -Apply
    Check 'setup: twice is the same' ((Get-Content "$A/CLAUDE.md" -Raw) -ceq $before)
    $null = G $A add -A; $null = G $A commit -m 'Pipeline'; $null = G $A push origin main
    # What a person fills in: a version file, a device check, a long suite, a protected path, a trailer, the stand-in.
    Edit-Settings $A {
        param($s)
        $s.version = @{ file = 'version.txt'; pattern = '^version={version}$' }
        $s.suite = @{ checks = @(@{ name = 'tests'; run = 'pwsh -NoProfile -File tools/test.ps1' },
                @{ name = 'build'; on = 'release'; run = '$null = mkdir -Force dist && Copy-Item version.txt dist/app.txt' },
                @{ name = 'device'; run = 'pwsh -NoProfile -File tools/device.ps1'; infra = @(2) },
                @{ name = 'journey'; layer = 'core'; run = 'pwsh -NoProfile -File tools/walk.ps1 journey'; infra = @(2) },
                @{ name = 'sync'; layer = 'feature'; run = 'pwsh -NoProfile -File tools/walk.ps1 sync'; infra = @(2) },
                @{ name = 'backup'; layer = 'feature'; run = 'pwsh -NoProfile -File tools/walk.ps1 backup'; infra = @(2) },
                @{ name = 'old-os'; layer = 'super'; run = 'pwsh -NoProfile -File tools/walk.ps1 old-os'; infra = @(2) })
            rules = @(@{ match = '^src/sync'; checks = @('tests', 'build', 'device'); suites = @('sync'); app = $true; why = 'sync' }, @{ match = '^src/'; checks = @('tests', 'build', 'device'); suites = @(); app = $true }, @{ match = '^tools/'; checks = @('tests'); app = $false }) }
        $s.levels = @{ minor = @(@{ match = '^src/format'; why = 'the stored format' }) }
        $s.trailers = @(@{ paths = @('src/prompt.txt'); trailer = 'Prompt-check'; why = 'the prompt changed' })
        $s.release.artifacts = @(@{ from = 'dist/app.txt'; as = 'alpha-{version}.txt'; upload = $true })
        $s.watcher = @{ poll = 2; fixers = 0; busyAt = 100 }   # over 100% is never: this computer's real load decides nothing here
    } 'Settings'
    $local = "$A/.pipeline/local.json"; $j = Get-Content $local -Raw | ConvertFrom-Json -AsHashtable; $j.watcher = @{ claude = "$T/bin/claude.exe" }; $j | ConvertTo-Json -Depth 5 | Set-Content $local
    '/dist/' | Add-Content "$A/.git/info/exclude"
    Has 'status: says what is on' (Pipe $A status) 'parts: +worker, integrate, watcher[\s\S]*releases: +off[\s\S]*queued: +nothing'
    Has 'a part that is off says so' $(Edit-Settings $A { param($s) $s.parts = @('worker') } 'Off'; Pipe $A watch -Once) "belongs to the watcher part"
    Edit-Settings $A { param($s) $s.parts = @('worker', 'integrate', 'watcher') } 'On'
    Has 'a typo in the settings stops it' $(Edit-Settings $A { param($s) $s.relase = 1 } 'Typo'; Pipe $A status) "'relase' is not a setting"
    Edit-Settings $A { param($s) $s.Remove('relase') } 'No typo'

    # ---- a worker ----
    $w = New-Work $A 'red' 'src/red.txt' 'red'
    Has 'work: registered' (Pipe $w work list) 'red  working  normal'
    Has 'work: refused in the main checkout' (Pipe $A work start -Minutes 5 -Summary 'Not from here please') 'worktree of its own'
    'x' | Set-Content "$w/src/loose.txt"; Has 'work: nothing loose is queued' (Pipe $w work queue) 'NOT QUEUED: Commit or remove'; Remove-Item "$w/src/loose.txt"
    Has 'work: tests in one line' (Pipe $w test) '^PASS \(\d+s\): 3 tests passed'
    Has "work: this project's own scripts" (Pipe $w check-scripts) '^PASS: \d+ scripts'
    Has 'work: the release checks for real, by hand' (Pipe $w yield -Run 'pwsh -NoProfile -File .claude/pipeline.ps1 suite -Full -Release -LogDir .pipeline/logs/try') 'SUITE PASSED in .*: tests, build, device'
    $sha = "$(G $w rev-parse HEAD)"; $said = Pipe $w work queue
    Has 'work: queued, on a fresh branch' $said 'Queued red at[\s\S]*now on red-n2'
    Check 'work: the tag names that commit' ("$(G $A ls-remote origin refs/tags/ready/red)" -match $sha)

    # ---- merged, with releases off ----
    $null = Pipe $A watch -Once
    Check 'releases off: merged only' (Last $A) 'red merged (no release)'
    Check 'releases off: no tag' "$(G $A tag)" ''
    Check 'the queue is empty again' (Queued $A) ''
    Check 'the commit is in the remote trunk' $(G $A merge-base --is-ancestor $sha origin/main; $code) 0
    Check 'the worktree and both branches are gone' "$(Test-Path $w) $(G $A branch --list 'red*')" 'False '

    # ---- a release of two ----
    Edit-Settings $A { param($s) $s.release.enabled = $true } 'Releases on'
    $w1 = New-Work $A 'blue' 'src/blue.txt' 'blue'; $w2 = New-Work $A 'green' 'src/green.txt' 'green'
    $null = Pipe $w1 work queue; $null = Pipe $w2 work queue
    # An open session in one of them: its worktree must stay, and it must hear the news.
    @{ cwd = $w1; name = 'worker: blue'; kind = 'interactive'; status = 'busy'; hostSessionId = 'local_test-blue' } | ConvertTo-Json | Set-Content "$T/config/sessions/$PID.json"
    $null = Pipe $A watch -Once
    Check 'two branches, one release' (Last $A 2) 'blue released v0.1.1; green released v0.1.1'
    Check 'the version is written and tagged' "$(G $A show v0.1.1:version.txt) $(G $A ls-remote --tags origin v0.1.1 | Measure-Object | ForEach-Object Count)" 'version=0.1.1 1'
    Check 'its file is kept' "$(Get-Content "$A/.pipeline/releases/v0.1.1/alpha-0.1.1.txt")" 'version=0.1.1'
    Check 'an open session keeps its worktree, a closed one does not' "$(Test-Path $w1) $(Test-Path $w2)" 'True False'
    Has 'the open session is told' (Get-Content "$T/bin/messages.log") 'TO worker: blue: \[alpha release watcher\] blue \(ready \w{7}\): released v0\.1\.1'
    Remove-Item "$T/config/sessions/$PID.json"

    # ---- a bad one among four: halves, then only it goes back ----
    foreach ($x in 'c1', 'c2', 'c3') { $null = Pipe (New-Work $A $x "src/$x.txt" $x) work queue }
    $wb = New-Work $A 'bad' 'src/bad.txt' 'BROKEN'; $null = Pipe $wb work queue
    $null = Pipe $A watch -Once; Check 'a failed batch is split' ((Last $A 4) -replace '\w+ (split)', '$1') 'split; split; split; split'
    Check 'and nothing of it reached the remote' "$(G $A rev-parse origin/main)" "$(G $A rev-parse 'v0.1.1^{commit}')"
    for ($i = 0; $i -lt 6 -and (Queued $A); $i++) { $null = Pipe $A watch -Once }
    $h = Get-Content "$A/.pipeline/logs/integration-history.md"
    foreach ($x in 'c1', 'c2', 'c3') { Has "$x is released" $h "\| $x \| released v" }
    Has 'the bad one is sent back' $h '\| bad \| reverted'
    Check 'the good ones took two releases or three, not four' (@(G $A tag).Count -in 3, 4)
    $null = G $A fetch origin
    Has 'its report is on its branch' (G $A show origin/bad:INTEGRATION_FAILURE.md) 'Failed step:\*\* suite[\s\S]*tests'
    Check 'the trunk is green' "$(Test-Path "$A/src/bad.txt")" 'False'
    Has 'with no session, the watcher says who was not told' (Get-Content "$A/.pipeline/logs/watcher.log") 'FIXER: off here \(watcher\.fixers\)\. bad was reverted'

    # ---- fixed and queued again: all of it comes back, not only the fix ----
    $null = G $wb switch bad; $null = G $wb merge --ff-only origin/bad
    Has 'a report still there stops the queue' (Pipe $wb work queue) 'INTEGRATION_FAILURE\.md is still here'
    'more' | Set-Content "$wb/src/bad.txt"; $null = G $wb rm INTEGRATION_FAILURE.md; $null = G $wb add -A; $null = G $wb commit -m 'Fix'
    $null = Pipe $wb work queue; $null = Pipe $A watch -Once
    Has 'the fix is released' (Last $A) '^bad released v'
    Check 'with the first attempt back in' "$(Get-Content "$A/src/bad.txt" -ErrorAction SilentlyContinue)" 'more'

    # ---- a conflict ----
    $x1 = New-Work $A 'left' 'src/a.txt' 'left'; $x2 = New-Work $A 'right' 'src/a.txt' 'right'
    $null = Pipe $x1 work queue; $null = Pipe $x2 work queue; $null = Pipe $A watch -Once
    Has 'one of two that clash is released, the other sent back' (Last $A 2) '(left|right) rejected \(conflict\)'
    Check 'the queue has neither' (Queued $A) ''

    # ---- the machine's fault, a missing trailer, a minor release ----
    New-Item "$T/device-down" | Out-Null; $wd = New-Work $A 'dev' 'src/dev.txt' 'dev'; $null = Pipe $wd work queue
    $null = Pipe $A watch -Once; Check "the machine's fault: nobody is sent back" "$(Last $A) $(Queued $A)" 'dev infra dev'
    $null = Pipe $A watch -Once; $null = Pipe $A watch -Once
    Has 'after two tries it is left out, loudly' (Get-Content "$A/.pipeline/logs/watcher.log") 'BLOCKED: ready/dev@'
    Check 'and not run a third time' @(Select-String '\| dev \| infra' "$A/.pipeline/logs/integration-history.md").Count 2
    Remove-Item "$T/device-down"; $null = G $A push origin :refs/tags/ready/dev
    $wp = New-Work $A 'prompt' 'src/prompt.txt' 'say hi'; $null = Pipe $wp work queue; $null = Pipe $A watch -Once
    Has 'a change that needs a line in its message, without it' (Get-Content "$A/.pipeline/logs/integration-history.md" -Tail 1) 'prompt \| rejected \(conflict\) \| missing: no ''Prompt-check:'''
    $wf = New-Work $A 'format' 'src/format.txt' 'v2'; $null = Pipe $wf work queue; $null = Pipe $A watch -Once
    Has 'a rule makes a minor release' (Last $A) 'format released v0\.2\.0'
    Has 'which runs the long suite, last, with the release before it' (Get-Content (Get-ChildItem "$A/.pipeline/logs" -Recurse -Filter journey.txt | Select-Object -Last 1)) 'minor 0\.2\.0 .*v0\.1\.\d+$'

    # ---- the device tests a release runs, and a computer too busy for them ----
    $line = { Get-Content "$A/.pipeline/logs/integration-history.md" -Tail 1 }
    $newest = { param($name) Get-Content (Get-ChildItem "$A/.pipeline/logs" -Recurse -Filter $name | Sort-Object LastWriteTime | Select-Object -Last 1) }
    $wy = New-Work $A 'syncing' 'src/sync.txt' 'sync'; $null = Pipe $wy work level -Level minor; $null = Pipe $wy work queue; $null = Pipe $A watch -Once
    Has 'device tests: a changed file chooses its suite' (& $line) 'syncing \| released v0\.3\.0 \| minor; passed: the core test, and the suites sync;'
    Has 'device tests: and the report says what was not tested' (& $newest 'TESTS.txt') 'NOT TESTED: backup, old-os'
    $wu = New-Work $A 'wallet' 'wallet.txt' 'a new area'; $null = Pipe $wu work level -Level minor; $null = Pipe $wu work queue; $null = Pipe $A watch -Once
    Has 'device tests: a path with no rule runs every feature suite' (& $line) 'wallet \| released v0\.4\.0 \| minor; passed: the core test, and the suites sync, backup;'
    Has 'device tests: and is named' (& $newest 'TESTS.txt') 'NO RULE in \.claude/pipeline\.json for: wallet\.txt'
    Has 'device tests: not everything has passed yet' (Pipe $A status) 'the super-suite has not passed yet'
    $null = Pipe $A work super      # for the next release, below
    New-Item "$T/starved" | Out-Null; $ws = New-Work $A 'slow' 'src/sync2.txt' 'slow'; $null = Pipe $ws work level -Level minor; $null = Pipe $ws work queue; $trunk = "$(G $A rev-parse origin/main)"
    $runs = { @(Select-String '\| slow \| infra' "$A/.pipeline/logs/integration-history.md").Count }
    $null = Pipe $A watch -Once
    Has "a starved test: the machine's fault, with the reason" (& $line) 'slow \| infra \| .*the devices waited 60% of the time'
    Edit-Settings $A { param($s) $s.watcher.busyAt = -1 } 'Always busy'; $trunk = "$(G $A rev-parse origin/main)"
    $null = Pipe $A watch -Once; $null = Pipe $A watch -Once
    Check 'a starved test: the next run waits while the computer is busy' (& $runs) 1
    $null = Pipe $A work release-now; $null = Pipe $A watch -Once; Check 'a starved test: "release now" does not' (& $runs) 2
    Edit-Settings $A { param($s) $s.watcher.busyAt = 100 } 'Calm'; $trunk = "$(G $A rev-parse origin/main)"
    $null = Pipe $A watch -Once; Check 'a starved test: one calm look is not enough' (& $runs) 2
    $null = Pipe $A watch -Once; Check 'a starved test: two are, and it runs again past the usual two tries' (& $runs) 3
    Check 'a starved test: nothing is reverted, and the branch gets no report' "$(Queued $A) $(G $A rev-parse origin/main) $(G $A ls-tree --name-only origin/slow INTEGRATION_FAILURE.md)$(G $A log --format=%s --grep='Revert .Integrate slow' main)" "slow $trunk "
    Remove-Item "$T/starved"; $null = Pipe $A watch -Once; $null = Pipe $A watch -Once
    Has 'a starved test: released, once the computer has room' (& $line) 'slow \| released v0\.5\.0 \| minor; passed: the super-suite;'
    Has 'device tests: when everything last passed' (Pipe $A status) 'the super-suite last passed on v0\.5\.0, today'

    # ---- guards ----
    $wz = New-Work $A 'zed' 'src/zed.txt' 'zed'; $null = Pipe $wz work queue
    'mine' | Set-Content "$A/src/a.txt"; $null = Pipe $A watch -Once
    Check "someone's edit in the main checkout is waited for, and kept" "$(Queued $A) $(Get-Content "$A/src/a.txt")" 'zed mine'; $null = G $A checkout -- src/a.txt
    $env:STANDIN_CRASH = '1'; $null = Pipe $A watch -Once; $env:STANDIN_CRASH = $null
    Has 'a run that dies is noticed' (Get-Content "$A/.pipeline/logs/watcher.log") 'WARNING: no history line for zed'
    $null = G $A push origin "HEAD:refs/tags/ready/x;calc"
    $null = Pipe $A watch -Once; Has 'a name that could run something never does' (Get-Content "$A/.pipeline/logs/watcher.log") "IGNORED: 'ready/x;calc'"
    Has 'and the rest goes on' (Last $A) 'zed released v'
    $null = G $A push origin ':refs/tags/ready/x;calc'
    $lock = [IO.File]::Open("$A/.pipeline/integrate.lock", 'OpenOrCreate', 'ReadWrite', 'None')
    try { Has 'one integration at a time' (Pipe $A preflight) 'already running' } finally { $lock.Dispose() }

    # ---- a trunk that isn't the remote's, runs that end badly, and attempts that don't ----
    # In a folder with an apostrophe, which every command line has to survive. Its version is in its tags.
    $D = New-Project "de'lta"; $null = Setup $D -Parts watcher -Test 'pwsh -NoProfile -File tools/test.ps1' -Apply
    '.env' | Add-Content "$D/.gitignore"; $null = G $D add -A; $null = G $D commit -m 'Pipeline'; $null = G $D push origin main
    Edit-Settings $D { param($s) $s.watcher = @{ poll = 2; fixers = 0; busyAt = 100; attempts = 9 }; $s.release.enabled = $true } 'Settings'
    $l3 = "$D/.pipeline/local.json"; $j = Get-Content $l3 -Raw | ConvertFrom-Json -AsHashtable; $j.watcher = @{ claude = "$T/bin/claude.exe" }; $j | ConvertTo-Json -Depth 5 | Set-Content $l3
    $level = { $null = G $D fetch origin; "$(G $D rev-parse main)" -eq "$(G $D rev-parse origin/main)" }
    $dlog = "$D/.pipeline/logs/watcher.log"
    $w = New-Work $D 'half' 'src/half.txt' 'BROKEN'; $null = Pipe $w work queue
    $env:STANDIN_CRASH = 'merged'; $null = Pipe $D watch -Once; $env:STANDIN_CRASH = $null
    Check 'a run that dies after its merge: nothing of it stays' "$(& $level) $(Queued $D)" 'True half'
    Has 'and it is said' (Get-Content $dlog) 'REPAIR: the last run ended early\. 1 commit it never pushed is off main'
    $null = Pipe $D watch -Once; Check 'the next run tests it, and does not call it merged' (Last $D) 'half reverted'
    $limit = { param($n) $j = Get-Content $l3 -Raw | ConvertFrom-Json -AsHashtable; $j.watcher.runMinutes = $n; $j | ConvertTo-Json -Depth 5 | Set-Content $l3 }
    & $limit 1; $env:STANDIN_CRASH = 'hang'; $w = New-Work $D 'long' 'src/long.txt' 'long'; $null = Pipe $w work queue; $null = Pipe $D watch -Once; $env:STANDIN_CRASH = $null; & $limit 360
    Check 'a run that hangs is stopped, and its merge undone' "$(Last $D) $(& $level) $(G $D status --porcelain -uno) $(Queued $D)" 'long infra True  long'
    'x' | Set-Content "$D/mine.txt"; $null = G $D add mine.txt; $null = G $D commit -m 'Not pushed yet'; $runs = @(Get-Content "$D/.pipeline/logs/integration-history.md").Count
    $null = Pipe $D watch -Once
    Check "someone's own commit on the trunk is never pushed for them" "$(G $D rev-list --count origin/main..main) $(@(Get-Content "$D/.pipeline/logs/integration-history.md").Count - $runs) $(Queued $D)" '1 0 long'
    Has 'and the watcher says why it waits' (Get-Content $dlog) "WAITING: 1 queued, but 1 commit on main isn't on origin/main \('Not pushed yet'\)"
    Has 'by hand it is refused too' (Pipe $D preflight) "not ready: 1 commit on main"; $null = G $D push origin main
    # A push that fails for a reason that isn't a newer trunk.
    "#!/bin/sh`nwhile read old new ref; do if [ `"`$ref`" = refs/heads/main ] && [ -f ../push-down ]; then echo no space left; exit 1; fi; done; exit 0" | Set-Content "$T/de'lta.git/hooks/pre-receive" -NoNewline
    New-Item "$T/push-down" | Out-Null; $null = Pipe $D watch -Once
    Check 'a push that fails: nothing stays here, the tag either' "$(Last $D) $(& $level) $(G $D tag -l 'v*') $(Queued $D)" 'long infra True  long'
    $w = New-Work $D 'worse' 'src/worse.txt' 'BROKEN'; $null = Pipe $w work queue; $null = G $D push origin :refs/tags/ready/long; $null = Pipe $D watch -Once
    Check 'nor when it was a revert' "$(Last $D) $(& $level) $(Queued $D)" 'worse infra True worse'; Remove-Item "$T/push-down"; $null = G $D push origin :refs/tags/ready/worse
    # Two at once: one by hand holds no lock, but it has a fresh log folder.
    $w = New-Work $D 'solo' 'src/solo.txt' 'solo'; $null = Pipe $w work queue; $runs = @(Get-Content "$D/.pipeline/logs/integration-history.md").Count
    $by = "$D/.pipeline/logs/integrate-$((Get-Date).ToUniversalTime().AddMinutes(1).ToString('yyyyMMddTHHmmssZ'))"; $null = New-Item -ItemType Directory $by; 'at work' | Set-Content "$by/01-tests.log"
    $null = Pipe $D watch -Once; Check 'the watcher waits for a run by hand' "$(@(Get-Content "$D/.pipeline/logs/integration-history.md").Count - $runs) $(Queued $D)" '0 solo'
    $two = '.pipeline/logs/integrate-20200101T000000Z'; $null = New-Item -ItemType Directory "$D/$two"; Has 'a second one by hand is refused' (Pipe $D preflight -Logs $two) 'not ready: someone integrates by hand'
    Add-Content "$D/.pipeline/logs/integration-history.md" "$((Get-Date).ToUniversalTime().ToString('yyyy-MM-dd HH:mm:ss'))Z | - | skipped | not ready"; $null = New-Item "$D/$two/ENDED"
    $null = Pipe $D watch -Once; Check "and its history line doesn't end the wait for the first" "$(@(Get-Content "$D/.pipeline/logs/integration-history.md").Count - $runs) $(Queued $D)" '1 solo'; $null = New-Item "$by/ENDED"
    # What only that worktree has: a copied file the worker changed is no copy any more.
    Edit-Settings $D { param($s) $s.worktrees = @{ copy = @('.env') } } 'Copies'; 'KEY=0' | Set-Content "$D/.env"; 'KEY=1' | Set-Content "$w/.env"; $null = Pipe $D watch -Once
    Has 'a merged worktree with an ignored file of its own is kept' (Get-Content "$D/.pipeline/logs/integration-history.md" -Tail 1) 'solo \| released v0\.0\.1 .*may be the only copy \(\.env\)'
    Check 'and the file is there' "$(Get-Content "$w/.env")" 'KEY=1'
    # Three attempts.
    $w = New-Work $D 'thrice' 'src/one.txt' 'BROKEN'; $null = Pipe $w work queue; $null = Pipe $D watch -Once
    foreach ($i in 2, 3) {
        $null = G $w fetch origin thrice; $null = G $w switch thrice; $null = G $w merge --ff-only origin/thrice; $null = G $w rm INTEGRATION_FAILURE.md
        $(if ($i -eq 2) { 'BROKEN' } else { 'fine' }) | Set-Content "$w/src/two.txt"; if ($i -eq 3) { 'fine' | Set-Content "$w/src/one.txt" }; 'new' | Set-Content "$w/src/new$i.txt"
        $null = G $w add -A; $null = G $w commit -m "Fix $i"; $null = Pipe $w work queue; $tip = "$(G $D rev-parse thrice)"; $null = Pipe $D watch -Once
    }
    Check 'the third attempt brings all of the branch' "$(Last $D) $(@(G $D diff --stat $tip main -- src/one.txt src/two.txt src/new2.txt src/new3.txt).Count)" 'thrice released v0.0.2 0'
    # Names and versions.
    $w = New-Work $D 'fix#12' 'src/g.txt' 'ok'; Has 'a name the watcher would ignore is refused' (Pipe $w work queue) 'NOT QUEUED: the watcher takes only.*git branch -m fix-12'
    Check 'and nothing is pushed' "$(G $D ls-remote origin '*fix*')" ''; $null = G $w branch -m fix-12
    $other = "$T/other"; $null = git clone -q "$T/de'lta.git" $other 2>&1; $null = G $other commit --allow-empty -m 'Elsewhere'; $null = G $other tag v0.0.3; $null = G $other push origin v0.0.3; $null = G $D tag v0.1.0-beta.1
    $null = Pipe $w work queue; $null = Pipe $D watch -Once
    Check 'a version tagged elsewhere is not used again, and a beta is none' (Last $D) 'fix-12 released v0.0.4'
    foreach ($old in @(G $D tag -l 'v*')) { $null = G $D push origin ":refs/tags/$old"; $null = G $D tag --delete $old }; $null = G $D tag v2.1; $null = G $D push origin v2.1
    $w = New-Work $D 'odd' 'src/odd.txt' 'odd'; $null = Pipe $w work queue; $null = Pipe $D watch -Once
    Check 'with tags that are no versions it waits' "$(Queued $D) $(G $D tag -l 'v*')" 'odd v2.1'; Has 'and says so' (Get-Content $dlog) "v2\.1 isn't vX\.Y\.Z"
    $null = G $D tag v2.1.0; $null = G $D push origin v2.1.0; $null = Pipe $D watch -Once; Check 'then goes on from there' (Last $D) 'odd released v2.1.1'
    $env:STANDIN_CRASH = 'pushed'; $w = New-Work $D 'mute' 'src/mute.txt' 'mute'; $null = Pipe $w work queue; $null = Pipe $D watch -Once; $env:STANDIN_CRASH = $null
    Check 'a run that dies after its push: what it released is told' "$(Last $D) $(& $level) $(Queued $D)" 'mute released v2.1.2 True '
    Edit-Settings $D { param($s) $s.watcher.fixers = 1 } 'Fixer'; $w = New-Work $D 'ill' 'src/ill.txt' 'BROKEN'; $null = Pipe $w work queue; $null = Pipe $D watch -Once
    Check "a fixer starts in a folder with an apostrophe" (WaitFor { Select-String "FIXER in .*de'lta.*ill" "$T/bin/messages.log" -Quiet } 60)

    # ---- two projects at once, the dashboard, a drag ----
    $B = New-Project 'beta'; $null = Setup $B -Parts watcher -Test 'pwsh -NoProfile -File tools/test.ps1' -Apply
    $null = G $B add -A; $null = G $B commit -m 'Pipeline'; $null = G $B push origin main
    Edit-Settings $B { param($s) $s.watcher = @{ poll = 2; fixers = 0 }; $s.release.enabled = $true } 'Tags only'   # no version file
    $l2 = "$B/.pipeline/local.json"; $j = Get-Content $l2 -Raw | ConvertFrom-Json -AsHashtable; $j.watcher = @{ claude = "$T/bin/claude.exe" }; $j | ConvertTo-Json -Depth 5 | Set-Content $l2
    $d1 = New-Work $A 'done' 'src/done.txt' 'done' 60; $d2 = New-Work $A 'later' 'src/later.txt' 'later' 90
    $null = Start-Watch $A; $null = Start-Watch $B
    Check 'both watchers run' (WaitFor { (Test-Path "$A/.pipeline/board-data.js") -and (Test-Path "$B/.pipeline/board-data.js") -and (Test-Path "$A/.pipeline/state/watcher.json") -and (Test-Path "$B/.pipeline/state/watcher.json") })
    $ua = Address $A; $ub = Address $B
    Check 'on different ports' (([uri]$ua).Port -ne ([uri]$ub).Port)
    Has 'the dashboard answers' (Invoke-WebRequest $ua -TimeoutSec 10).Content 'window\.__BOARD__'
    function Board($url) { (Invoke-WebRequest "${url}board-data.js" -TimeoutSec 10).Content -replace '^window\.__BOARD__ = ', '' -replace ';$', '' | ConvertFrom-Json }
    Check 'each shows its own project' "$((Board $ua).repo) $((Board $ub).repo)" 'alpha beta'
    Check 'work in progress is on it' (WaitFor { (Board $ua).working.branch -contains 'later' })
    Check 'a wrong key gets nothing' (Invoke-WebRequest "http://127.0.0.1:$(([uri]$ua).Port)/nope/" -SkipHttpErrorCheck).StatusCode 404
    $other = Start-Watch $A; $null = $other.WaitForExit(60000)
    Check 'a second watcher of one project ends at once' $other.ExitCode 0
    $null = Pipe $d1 work queue   # held only if something is locked in with it
    $post = { param($branch, $version, $origin) (Invoke-WebRequest "${ua}pin" -Method Post -ContentType 'application/json' -Headers @{ Origin = $origin } -Body (@{ branch = $branch; version = $version } | ConvertTo-Json -Compress) -SkipHttpErrorCheck).StatusCode }
    $mine = "http://127.0.0.1:$(([uri]$ua).Port)"
    Check 'another page cannot move anything' (& $post 'later' 'v9.9.9' 'https://example.com') 403
    Check 'the page can ask' (& $post 'later' 'v9.9.9' $mine) 202
    Check 'an old release says no' (WaitFor { (Board $ua).pinNote.text -match "can't take changes any more" })
    Has 'the queued one is released meanwhile' $(WaitFor { (Last $A) -match 'done released' }; Last $A) 'done released'
    Check 'and then the board has the next version' (WaitFor { $r = @((Board $ua).releases | Where-Object open)[0]; $r -or (Board $ua).after })
    $d3 = New-Work $A 'quick' 'src/quick.txt' 'quick' 1
    $target = (Board $ua).after; $next = @((Board $ua).releases | Where-Object open)[0].version; if ($next) { $target = $next }
    Check 'a lock is taken' $(& $post 'later' $target $mine; WaitFor { (Board $ua).pinNote.text -match 'is locked into' }) '202 True'
    $null = Pipe $d3 work queue
    Check 'the release is held for the locked change' (WaitFor { $p = Board $ua; $p.holding -and $p.plan -match 'you put later in this release' })
    if ($Hold) {
        Write-Host "`nHOLDING. Dashboard: $ua`nEnd it: create $T/end"
        while (-not (Test-Path "$T/end")) { Start-Sleep 1 }
    }
    Edit-Settings $A { param($s) $s.watcher.saveFactor = 3 } 'Tune'
    Check 'a settings change starts it again by itself' (WaitFor { @(Select-String 'Watcher started' "$A/.pipeline/logs/watcher.log" | Select-Object -Last 1).LineNumber -gt @(Select-String 'settings or the plugin changed' "$A/.pipeline/logs/watcher.log" | Select-Object -Last 1).LineNumber -and (Select-String 'settings or the plugin changed' "$A/.pipeline/logs/watcher.log" -Quiet) })
    Check 'the lock outlives that' (WaitFor { try { (Board $ua).holding } catch { $false } })
    $null = Pipe $d2 work queue
    Check 'then both go together' (WaitFor { $r = @((Last $A 2) -split '; ' | ForEach-Object { ($_ -split ' ', 2)[1] } | Select-Object -Unique); (Last $A 2) -match 'later' -and $r.Count -eq 1 -and "$r" -match '^released' })
    $bw = New-Work $B 'solo' 'src/solo.txt' 'solo'; $null = Pipe $bw work queue
    Check 'the other project releases on its own, by tag alone' (WaitFor { (Test-Path "$B/.pipeline/logs/integration-history.md") -and (Last $B) -match 'solo released v0\.0\.1' })
    $null = Pipe $A stop -Only Watcher
    Check 'stopping one' "$(Test-Path "$A/.pipeline/state/watcher.json") $(Test-Path "$B/.pipeline/state/watcher.json")" 'False True'
    Check 'leaves the other running' (Invoke-WebRequest $ub -TimeoutSec 10).StatusCode 200

    # ---- the pre-release lane, a fixer, Remote Control ----
    Edit-Settings $A {
        param($s) $s.watcher.fixers = 1; $s.watcher.remoteControl = $true
        $s.prerelease = @{ enabled = $true; build = '$null = mkdir -Force dist && Set-Content dist/pre.txt "$env:PIPELINE_VERSION"'; artifact = 'dist/pre.txt'; as = 'alpha-{version}-prerelease.txt'
            check = 'if ((Get-Content $env:PIPELINE_ARTIFACT) -ne $env:PIPELINE_VERSION) { "wrong version"; exit 1 }'; refuse = 'if (Test-Path src/newformat.txt) { "it writes a format the release cannot open"; exit 1 }' }
    } 'Lane'
    $pr = New-Work $A 'trial' 'src/trial.txt' 'trial'; Has 'pre-release: asked for' (Pipe $pr work prerelease) 'Asked for a pre-release of trial'
    $null = Pipe $A watch -Once; $tag = "$(G $A describe --tags --abbrev=0 --match 'v*' origin/main)".Substring(1)
    Check 'pre-release: built, checked and kept' "$(Get-Content "$A/.pipeline/prereleases/alpha-$tag.1-prerelease.txt" -ErrorAction SilentlyContinue)" "$tag.1"
    Check 'pre-release: no tag, and its worktree is gone' "$(G $A tag --list "v$tag.1")$(Test-Path "$A/.pipeline/prerelease-build")" 'False'
    $pr2 = New-Work $A 'risky' 'src/newformat.txt' 'x'; $null = Pipe $pr2 work prerelease; $null = G $A push origin 'HEAD:refs/tags/prerelease/$(calc)'; $null = Pipe $A watch -Once
    Has 'pre-release: an odd name is left out, and said' (Get-Content "$A/.pipeline/logs/watcher.log") "IGNORED: 'prerelease/\`$\(calc\)'"; $null = G $A push origin ':refs/tags/prerelease/$(calc)'
    Has 'pre-release: refused by the project, with its reason' (Get-Content "$A/.pipeline/state/prereleases-done.txt" -Tail 1) 'risky\t\w+\trefused.*a format the release cannot open'
    $f1 = New-Work $A 'sick' 'src/sick.txt' 'BROKEN'; $null = Pipe $f1 work queue; $null = Pipe $A watch -Once
    Check 'a failed branch with nobody on it gets a fixer' (WaitFor { Select-String 'FIXER in .*sick' "$T/bin/messages.log" -Quiet })
    $rc = Start-Pipe $A 'remote'
    Check 'remote control: starts' (WaitFor { Select-String 'remote-control in' "$T/bin/messages.log" -Quiet })
    Has 'remote control: ends on Ctrl+C, never killed' (Pipe $A stop -Only RemoteControl) 'exited cleanly'
    Check 'remote control: and its script too' ($rc.WaitForExit(15000))

    # ---- one part only, and a project with its own pipeline ----
    $C = New-Project 'gamma'; $null = Setup $C -Parts worker -Apply; $null = G $C add -A; $null = G $C commit -m 'Workers'; $null = G $C push origin main
    Check 'worker only: no word of a coordinator' ((Get-Content "$C/CLAUDE.md" -Raw) -match 'Release Coordinator|work queue') 'False'
    $cw = New-Work $C 'one' 'src/one.txt' 'one'
    Has 'worker only: queue says what to do instead' (Pipe $cw work queue) 'nothing integrates queued work'
    Has 'worker only: finish teaches the estimate' $(Pipe $cw work finish; Get-Content "$C/.pipeline/state/estimates.csv") 'Finished: one[\s\S]*"20"'
    $sized = Pipe $cw plan -Request 'Rename the button' -Json | Out-String | ConvertFrom-Json
    Has 'worker only: dispatch finds the pipeline' "$($sized.Project.Work) $($sized.Project.WorkerRules)" 'pipeline\.ps1 work True'
    New-Item -ItemType Directory -Force "$C/tools/pipeline" | Out-Null; 'x' | Set-Content "$C/tools/pipeline/integrate.md"
    Has 'a project with its own coordinator is refused' (Setup $C -Parts watcher) 'has a pipeline of its own'; Remove-Item "$C/tools/pipeline" -Recurse
    # Finding the scripts: the plugin record, then a new version of it, then nothing.
    $env:APP_PIPELINE_HOME = $null; $rec = "$T/config/plugins/installed_plugins.json"
    foreach ($v in '1.0.0', '1.1.0') {
        $home2 = "$T/config/plugins/cache/x/p/$v"; New-Item -ItemType Directory -Force "$home2/skills" | Out-Null
        foreach ($k in 'pipeline', 'dispatch', 'integrate', 'app-development') { Copy-Item "$repo/skills/$k" "$home2/skills/$k" -Recurse }
        @{ version = 2; plugins = @{ 'p@x' = @(@{ installPath = $home2; lastUpdated = "2020-01-0$($v[2])T00:00:00Z"; version = $v }) } } | ConvertTo-Json -Depth 5 | Set-Content $rec
        Has "the launcher finds plugin $v" (Pipe $C status) "scripts: .*$([regex]::Escape($v))"
        if ($v -eq '1.1.0') { Remove-Item "$T/config/plugins/cache/x/p/1.0.0" -Recurse -Force; Check 'and nothing depends on the old one' $(Pipe $C status | Out-Null; $code) 0 }
    }
    Remove-Item "$T/config/plugins" -Recurse -Force; $null = Pipe $C status
    Check 'without a plugin, where it was set up from' $code 0
    $env:APP_PIPELINE_HOME = $scripts

    # ---- the sign-in task ----
    if ($Tasks) {
        Edit-Settings $B { param($s) $s.name = 'ZZ rehearsal beta' } 'Name'
        # The change of name makes it restart itself. A stop that falls in between must still end it.
        $null = WaitFor { Test-Path "$B/.pipeline/state/watcher-again" }; Has 'stop: in the middle of its own restart' (Pipe $B stop -Only Watcher) 'Release watcher \(pid \d+\) stopped'
        Start-Sleep 5; Check 'stop: and none comes up afterwards' (Test-Path "$B/.pipeline/state/watcher.json") 'False'; $said = Pipe $B autostart -On
        Has 'autostart: registered' $said 'Registered \\App pipeline\\ZZ rehearsal beta release watcher'
        $task = @(Get-ScheduledTask -TaskPath '\App pipeline\' | Where-Object TaskName -like 'ZZ rehearsal beta*')
        Check 'autostart: one task, running the launcher' "$($task.Count) $($task[0].Actions[0].Arguments -match 'beta\\\.claude\\pipeline\.ps1.* watch$')" '1 True'
        # Started by the real task, and again straight after a stop. A task gets none of this rehearsal's settings, so the launcher
        # sets them first: it must not find the real plugin, home or Claude.
        $launch = "$B/.claude/pipeline.ps1"; $real = Get-Content $launch -Raw; $real | Set-Content "$B/.claude/pipeline-real.ps1" -NoNewline
        (@('USERPROFILE', 'HOME', 'CLAUDE_CONFIG_DIR', 'APP_PIPELINE_HOME') | ForEach-Object { "`$env:$_ = '$([Environment]::GetEnvironmentVariable($_))'" }) + '& "$PSScriptRoot/pipeline-real.ps1" @args; exit $LASTEXITCODE' | Set-Content $launch
        $pids = foreach ($i in 1, 2) {
            $said = Pipe $B autostart -On -StartNow; Has "autostart: start $i says which process runs" $said 'started \(pid \d+\)'
            $id = if ("$said" -match 'started \(pid (\d+)\)') { $Matches[1] }; $id
            Check "autostart: and it does, alone, after start $i" "$((Get-Content "$B/.pipeline/state/watcher.json" -Raw | ConvertFrom-Json).pid -eq $id) $([bool](Get-Process -Id $id -ErrorAction SilentlyContinue))" 'True True'
            if ($i -eq 1) { Has 'autostart: one that runs is not started twice' (Pipe $B autostart -On -StartNow) "already running \(pid $id\)"; $null = Pipe $B stop -Only Watcher }
        }
        Check 'autostart: the second is a new one, and the first is gone' "$($pids[0] -ne $pids[1]) $([bool](Get-Process -Id $pids[0] -ErrorAction SilentlyContinue))" 'True False'
        $null = Pipe $B autostart -Off; $real | Set-Content $launch -NoNewline; Remove-Item "$B/.claude/pipeline-real.ps1"
        Check 'autostart: removed' @(Get-ScheduledTask | Where-Object TaskName -like 'ZZ rehearsal beta*').Count 0
        $null = Start-Watch $B; $null = WaitFor { Test-Path "$B/.pipeline/state/watcher.json" }
    }

    # ---- uninstall, with a watcher running ----
    $first = "$(G $B rev-list --max-parents=0 HEAD)"
    Has 'uninstall: shows first' (Setup $B -Uninstall) 'Nothing is changed yet'; Check 'uninstall: changes nothing yet' "$(G $B status --porcelain)" ''
    $said = Setup $B -Uninstall -RemoveState -Apply; Has 'uninstall: done' $said 'Done\.'
    Check 'uninstall: the watcher is gone' (WaitFor { try { $null = Invoke-WebRequest $ub -TimeoutSec 2; $false } catch { $true } } 20)
    Check 'uninstall: CLAUDE.md and .gitignore are as they were' "$(G $B diff $first -- CLAUDE.md .gitignore)" ''
    Check 'uninstall: nothing else is left' "$(Test-Path "$B/.claude/pipeline.json") $(Test-Path "$B/.claude/pipeline.ps1") $(Test-Path "$B/.pipeline") $(G $B for-each-ref refs/app-pipeline)" 'False False False '
    Check 'uninstall: the release and its tag stay' "$(G $B tag)" 'v0.0.1'
} finally {
    foreach ($d in 'alpha', 'beta') { if (Test-Path "$T/$d/.pipeline/state/watcher.json") { try { $null = Pipe "$T/$d" stop -WaitMinutes 1 } catch { } } }
    foreach ($x in $started) { if (-not $x.HasExited) { try { $x.Kill($true) } catch { } } }
    foreach ($k in $saved.Keys) { [Environment]::SetEnvironmentVariable($k, $saved[$k]) }
    if ($script:bad) { Write-Host "Left for a look: $T" } else { Remove-Item $T -Recurse -Force -ErrorAction SilentlyContinue }
}
Write-Host "$script:n checks in $([Math]::Round(((Get-Date) - $began).TotalMinutes, 1)) min"
if ($script:bad) { Write-Host "$script:bad FAILED"; exit 1 }
'ALL PASSED'
