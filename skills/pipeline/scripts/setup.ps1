# Sets a project up for the pipeline, or takes it out again. Shows every change first and makes none without -Apply.
#   setup.ps1 [-Project <folder>] [-Parts worker,integrate,watcher] [-Test "<command>"] [-Name "<name>"]            what it would do
#   setup.ps1 ... -Apply                                                                                            do it
#   setup.ps1 [-Project <folder>] -Uninstall [-RemoveState] [-Apply]
#
# It writes four things, and nothing else:
#   .claude/pipeline.json   the settings (yours to edit; a file that's there keeps what it says)
#   .claude/pipeline.ps1    the launcher that finds the plugin's scripts
#   .gitignore              the pipeline's own folder and the worktrees
#   CLAUDE.md               the workers' rules, between two markers
# and .pipeline/local.json, which stays on this computer. Releases, uploads, pre-releases and starting at sign-in stay off:
# each has its own switch. It never commits, pushes, starts anything or touches a branch.
param(
    [string]$Project = (Get-Location).Path,
    [string[]]$Parts = @(),
    [string]$Test,
    [string]$Name,
    [switch]$Uninstall,
    [switch]$RemoveState,
    [switch]$Apply
)
$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSVersion.Major -lt 7) { Write-Host 'This needs PowerShell 7 (pwsh). Install it, then run this again.'; exit 78 }
. (Join-Path $PSScriptRoot 'common.ps1')
$Parts = @($Parts | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim().ToLowerInvariant() } | Where-Object { $_ })
$root = Get-PipelineRoot $Project
$assets = Join-Path $PSScriptRoot '../assets'
$settingsFile = Join-Path $root '.claude/pipeline.json'; $launcher = Join-Path $root '.claude/pipeline.ps1'
$ignore = Join-Path $root '.gitignore'; $rules = Join-Path $root 'CLAUDE.md'; $local = Join-Path $root '.pipeline/local.json'
$ports = Join-Path $HOME '.app-pipeline/ports.json'
$start = '<!-- app-pipeline: start (written by the pipeline setup; it replaces what is between these two lines) -->'
$end = '<!-- app-pipeline: end -->'
$ignoreStart = '# app-pipeline: start'; $ignoreEnd = '# app-pipeline: end'
$utf8 = [Text.UTF8Encoding]::new($false)
function Read-Text([string]$file) { if (Test-Path -LiteralPath $file) { [IO.File]::ReadAllText($file) } else { '' } }
# A file keeps its own line endings: a whole-file change in the diff would hide the few lines this adds.
function Write-Text([string]$file, [string]$text) {
    $crlf = (Read-Text $file).Contains("`r`n"); $text = $text.Replace("`r`n", "`n"); if ($crlf) { $text = $text.Replace("`n", "`r`n") }
    New-Item -ItemType Directory -Force (Split-Path $file) | Out-Null; [IO.File]::WriteAllText($file, $text, $utf8)
}
# $text with the block between the two markers replaced by $block ('' takes it out), or added at the end.
function Set-Block([string]$text, [string]$from, [string]$to, [string]$block) {
    $text = $text.Replace("`r`n", "`n")
    $rx = [regex]('(?s)\n*' + [regex]::Escape($from) + '.*?' + [regex]::Escape($to) + '\n?')
    $rest = $rx.Replace($text, "`n", 1)
    if (-not $block) { if ($rx.IsMatch($text)) { return $rest.TrimStart("`n") }; return $text }
    $new = "$from`n$($block.Trim())`n$to`n"
    if ($rx.IsMatch($text)) { $m = $rx.Match($text); $lead = if ($m.Index -gt 0) { "`n`n" } else { '' }; return $text.Substring(0, $m.Index) + $lead + $new + $text.Substring($m.Index + $m.Length) }
    if ($text.Trim()) { $text.TrimEnd("`n") + "`n`n" + $new } else { $new }
}
function Show([string]$what, [string]$text) { "`n$what"; $text.TrimEnd() -split "`r?`n" | ForEach-Object { "    $_" } }

if ($Uninstall) {
    "Taking the pipeline out of $root"
    # Without its settings there's no telling which watcher, tasks and ports are this project's, and they'd be left running.
    $pipe = $null
    if (Test-Path -LiteralPath $settingsFile) {
        try { $pipe = Get-Pipeline $root } catch { Write-Host "Can't take it out while its settings can't be read. $($_.Exception.Message) Repair the file (git checkout -- .claude/pipeline.json), then run this again. Nothing is changed."; exit 78 }
    }
    $tasks = @(if ($pipe) { foreach ($t in $pipe.WatcherTask, $pipe.RemoteTask) { if (Get-ScheduledTask -TaskPath $pipe.TaskFolder -TaskName $t -ErrorAction SilentlyContinue) { $t } } })
    if ($pipe) { "  stop:    the watcher and Remote Control, if they run" }
    foreach ($t in $tasks) { "  remove:  the sign-in task '$t'" }
    "  remove:  .claude/pipeline.json, .claude/pipeline.ps1, and the marked blocks in CLAUDE.md and .gitignore"
    "  $(if ($RemoveState) { 'remove:  .pipeline/ (logs, history, kept releases)' } else { 'keep:    .pipeline/ (logs, history, kept releases). -RemoveState removes it' })"
    $left = @(git -C $root for-each-ref '--format=%(refname:short)' refs/app-pipeline 2>$null)
    if ($left.Count) { '  remove:  its own local refs (refs/app-pipeline)' }
    '  keep:    every branch, worktree, tag and release'
    $q = @(git -C $root ls-remote $(if ($pipe) { $pipe.Remote } else { 'origin' }) 'refs/tags/ready/*' 'refs/tags/prerelease/*' 2>$null | ForEach-Object { ($_ -split '\s+')[1] })
    if ($q.Count) { "  note:    still queued on the remote, and nothing will take them: $($q -join ', ')" }
    if (-not $Apply) { "`nNothing is changed yet. Add -Apply to do it."; exit 0 }
    if ($pipe) {
        Push-Location $root
        try { & (Get-Process -Id $PID).Path -NoProfile -File (Join-Path $PSScriptRoot 'install-autostart.ps1') -Off | ForEach-Object { "  $_" } } finally { Pop-Location }
        if (Get-Process -Id ([int](Read-Map (Join-Path $pipe.State 'watcher.json')).pid) -ErrorAction SilentlyContinue | Where-Object { $_.Id }) { 'The watcher is still running (an integration?). Nothing removed: run this again when it has ended.'; exit 1 }
        $desk = Get-DesktopShortcut $pipe; if ($desk -and $pipe.Settings.board.desktop -and (Test-Path -LiteralPath $desk)) { Remove-Item -LiteralPath $desk }
        $map = Read-Map $ports; if ($map.ContainsKey($pipe.Key)) { $map.Remove($pipe.Key); Save-Json $ports $map }
    }
    foreach ($f in $settingsFile, $launcher) { if (Test-Path -LiteralPath $f) { Remove-Item -LiteralPath $f } }
    foreach ($x in @(@($rules, $start, $end), @($ignore, $ignoreStart, $ignoreEnd))) {
        $old = Read-Text $x[0]; if (-not $old) { continue }
        $new = Set-Block $old $x[1] $x[2] ''
        if (-not $new.Trim()) { Remove-Item -LiteralPath $x[0] } elseif ($new -ne $old.Replace("`r`n", "`n")) { Write-Text $x[0] $new }
    }
    foreach ($r in $left) { git -C $root update-ref -d $(if ($r -like 'refs/*') { $r } else { "refs/$r" }) }
    if ($RemoveState -and (Test-Path -LiteralPath (Join-Path $root '.pipeline'))) { Remove-Item -LiteralPath (Join-Path $root '.pipeline') -Recurse -Force }
    'Done. Commit the change when it looks right.'
    exit 0
}

# ---- what the project is ----
$have = if (Test-Path -LiteralPath $settingsFile) { Read-Json $settingsFile } else { $null }
if (-not $Parts.Count) { $Parts = @(if ($have.parts) { $have.parts } else { 'worker' }) }
foreach ($x in $Parts) { if ($x -notin 'worker', 'integrate', 'watcher') { Write-Host "No part '$x': worker, integrate or watcher."; exit 64 } }
if ($Parts -contains 'watcher') { $Parts += 'integrate' }
$Parts = @('worker', 'integrate', 'watcher' | Where-Object { $_ -eq 'worker' -or $Parts -contains $_ })
# Two coordinators on one queue would both merge it.
$own = @('.claude/watch-releases.ps1', '.claude/commands/integrate.md', 'tools/pipeline/integrate.md' | Where-Object { Test-Path (Join-Path $root $_) })
if ($own.Count -and $Parts -contains 'integrate') { Write-Host "This project has a pipeline of its own ($($own -join ', ')). Both would take the same queue: move over on purpose, or set up only -Parts worker."; exit 78 }

# The trunk first, for its upstream names the remote. git lists remotes by name, so the first one means nothing.
$local0 = if ($have.trunk) { $have.trunk } else { @('main', 'master' | Where-Object { git -C $root rev-parse --verify --quiet "refs/heads/$_" })[0] }
if (-not $local0) { $local0 = "$(git -C $root branch --show-current)".Trim() }
$remotes = @(git -C $root remote 2>$null)
$remote = "$(@($have.remote, "$(if ($local0) { git -C $root config "branch.$local0.remote" })", 'origin' | Where-Object { $_ -and $remotes -contains $_ }) + $remotes | Select-Object -First 1)"
if (-not $remote -and $Parts -contains 'integrate') { Write-Host 'This repository has no remote, and the queue lives on one. Add a remote (a bare repository in another folder will do), then run this again.'; exit 78 }
$trunk = "$(git -C $root symbolic-ref --quiet --short "refs/remotes/$remote/HEAD" 2>$null)" -replace "^$([regex]::Escape($remote))/", ''
if (-not $trunk) { $trunk = $local0 }

# The test command and the version file, from what the folder holds. A guess, shown before anything is written.
function Find-Kind {
    $at = { param($f) Test-Path (Join-Path $root $f) }
    if (& $at 'package.json') {
        $j = try { Read-Json (Join-Path $root 'package.json') } catch { @{} }
        return @{ Test = $(if ($j.scripts.test) { 'npm test' }); File = $(if ($j.version) { 'package.json' }); Pattern = '^\s*"version"\s*:\s*"{version}"' }
    }
    if (& $at 'gradlew.bat') {
        $g = @('app/build.gradle.kts', 'app/build.gradle' | Where-Object { & $at $_ })[0]
        $android = $g -and (Read-Text (Join-Path $root $g)) -match 'versionCode'
        return @{ Test = '.\gradlew.bat --console=plain test'; File = $(if ($android) { $g }); Pattern = '^\s*versionName\s*=?\s*"{version}"'; Code = $(if ($android) { '^\s*versionCode\s*=?\s*{code}\s*$' }) }
    }
    if (& $at 'Cargo.toml') { return @{ Test = 'cargo test'; File = 'Cargo.toml'; Pattern = '^version\s*=\s*"{version}"' } }
    if (& $at 'pyproject.toml') { return @{ Test = 'python -m pytest'; File = $(if ((Read-Text (Join-Path $root 'pyproject.toml')) -match '(?m)^version\s*=') { 'pyproject.toml' }); Pattern = '^version\s*=\s*"{version}"' } }
    if (& $at 'go.mod') { return @{ Test = 'go test ./...' } }
    if (Get-ChildItem $root -File | Where-Object { $_.Extension -in '.sln', '.slnx', '.csproj' }) { return @{ Test = 'dotnet test' } }
    @{}
}
$kind = Find-Kind
# Only the pattern that's found exactly once can be written to.
if ($kind.File) { if ((Get-VersionPattern $kind.Pattern).Matches((Read-Text (Join-Path $root $kind.File))).Count -ne 1) { $kind.Remove('File') } }

# ---- what it will write ----
$s = [ordered]@{ name = $(if ($Name) { $Name } else { Split-Path $root -Leaf }); parts = $Parts; trunk = $trunk; remote = $(if ($remote) { $remote } else { 'origin' }); test = $(if ($Test) { $Test } else { "$($kind.Test)" }) }
if ($Parts -contains 'integrate') {
    if ($kind.File) { $s.version = [ordered]@{ file = $kind.File; pattern = $kind.Pattern }; if ($kind.Code) { $s.version.code = $kind.Code } }
    $s.suite = [ordered]@{ checks = @(if ($s.test) { [ordered]@{ name = 'tests'; run = $s.test } }); rules = @() }
    $s.release = [ordered]@{ enabled = $false; artifacts = @() }
}
if ($Parts -contains 'watcher') { $s.board = [ordered]@{ desktop = $false } }
if ($have) {
    foreach ($k in @($have.Keys)) { if ($k -ne 'parts') { $s[$k] = $have[$k] } }   # what it says stays
    if ($Test) { $s.test = $Test }; if ($Name) { $s.name = $Name }
    $trunk = $s.trunk
}
$bad = @(Test-Settings (Merge-Settings (Get-DefaultSettings) $s)); if ($bad.Count) { Write-Host "The settings wouldn't work: $($bad -join '; ')."; exit 78 }
$newSettings = ($s | ConvertTo-Json -Depth 8) + "`n"

$block = Read-Text (Join-Path $assets 'worker-rules.md')
foreach ($x in 'integrate', 'watcher') {
    $keep = $Parts -contains $x
    $block = [regex]::Replace($block, "(?s)<!-- if $x -->\r?\n(.*?)<!-- end $x -->\r?\n", $(if ($keep) { '$1' } else { '' }))
    $block = [regex]::Replace($block, "(?s)<!-- if not $x -->\r?\n(.*?)<!-- end not $x -->\r?\n", $(if ($keep) { '' } else { '$1' }))
}
$dirName = if ($s.worktrees.dir) { $s.worktrees.dir } else { '.claude/worktrees' }
$block = $block.Replace('{trunk}', $trunk).Replace('{remote}', $s.remote).Replace('{name}', $s.name).Replace('{worktrees}', $dirName)
$oldRules = Read-Text $rules; $newRules = Set-Block $oldRules $start $end $block
$oldIgnore = Read-Text $ignore; $newIgnore = Set-Block $oldIgnore $ignoreStart $ignoreEnd "/.pipeline/`n/$dirName/"
$newLauncher = Read-Text (Join-Path $assets 'launcher.ps1')

# A port nobody has: not another project's, and nothing is listening on it. Kept on this computer, not in the repository.
$key = $null; $mine = Read-Map $local; $port = [int]$mine.board.port
if ($Parts -contains 'watcher' -and -not $port) {
    $map = Read-Map $ports; $taken = @($map.Values | ForEach-Object { [int]$_ }) + @([Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners() | ForEach-Object { $_.Port })
    $port = 8791..8990 | Where-Object { $taken -notcontains $_ } | Select-Object -First 1
}

"Setting up the pipeline in $root"
"  parts: $($Parts -join ', ')   trunk: $trunk   remote: $($s.remote)   tests: $(if ($s.test) { $s.test } else { 'NOT FOUND: pass -Test, or set test in the file' })"
if ((Read-Text $settingsFile).Replace("`r`n", "`n") -ne $newSettings.Replace("`r`n", "`n")) { Show "$(if ($have) { 'CHANGE' } else { 'CREATE' }) .claude/pipeline.json" $newSettings }
if ((Read-Text $launcher).Replace("`r`n", "`n") -ne $newLauncher.Replace("`r`n", "`n")) { "`n$(if (Test-Path $launcher) { 'UPDATE' } else { 'CREATE' }) .claude/pipeline.ps1 (the launcher, $(@($newLauncher -split "`n").Count) lines)" }
if ($newIgnore -ne $oldIgnore.Replace("`r`n", "`n")) { Show "$(if ($oldIgnore) { 'ADD TO' } else { 'CREATE' }) .gitignore" "/.pipeline/`n/$dirName/" }
if ($newRules -ne $oldRules.Replace("`r`n", "`n")) { Show "$(if ($oldRules -match [regex]::Escape($start)) { 'UPDATE THE BLOCK IN' } elseif ($oldRules) { 'ADD TO' } else { 'CREATE' }) CLAUDE.md" $block }
if ($port) { "`nON THIS COMPUTER ONLY: .pipeline/local.json (dashboard port $port)" }
"`nStays off until you turn it on: releases (release.enabled), uploads (drive.enabled), pre-releases (prerelease.enabled), starting at sign-in (autostart -On)."
if (-not $Apply) { 'Nothing is changed yet. Add -Apply to do it.'; exit 0 }

Write-Text $settingsFile $newSettings; Write-Text $launcher $newLauncher; Write-Text $ignore $newIgnore; Write-Text $rules $newRules
$put = @{ home = $PSScriptRoot }; if ($port) { $put.board = @{ port = $port } }
New-Item -ItemType Directory -Force (Split-Path $local), (Split-Path $ports) | Out-Null
Save-Json $local (Merge-Settings $mine $put)
$pipe = Get-Pipeline $root
if ($port) { $map = Read-Map $ports; $map[$pipe.Key] = $port; Save-Json $ports $map }
"`nDone. Check the changes and commit them to $trunk$(if ($Parts -contains 'integrate') { ': the coordinator only runs on a clean main checkout' })."
'See what is on:  pwsh -NoProfile -File .claude/pipeline.ps1 status'
if ($Parts -contains 'watcher') { 'Start the watcher:  pwsh -NoProfile -File .claude/pipeline.ps1 watch' }
exit 0
