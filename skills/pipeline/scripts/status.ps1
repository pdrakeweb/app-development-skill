# What this project has turned on, what's running, and what's queued. Changes nothing.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1'); . (Join-Path $PSScriptRoot 'suite-map.ps1')
$Pipe = Get-Pipeline; $s = $Pipe.Settings; $on = { param($x) if ($x) { 'on' } else { 'off' } }
"$($Pipe.Name)  ($($Pipe.Root))"
"parts:        $(@($s.parts) -join ', ')"
"scripts:      $($Pipe.Home)"
"trunk:        $($Pipe.Trunk) on $($Pipe.Remote)"
"tests:        $(if ($s.test) { $s.test } else { 'not set' })"
"checks:       $(if (@($s.suite.checks).Count) { @($s.suite.checks | ForEach-Object { $_.name }) -join ', ' } else { 'the tests' })"
"releases:     $(& $on $s.release.enabled)   uploads: $(& $on $s.drive.enabled)   pre-releases: $(& $on $s.prerelease.enabled)"
"latest:       $(if ($t = Get-LatestTag $Pipe) { $t } else { 'no release yet' })"
if (@($s.suite.checks | Where-Object { $_.layer }).Count) { "device tests: $(Get-SuperLast $Pipe)$(if (Test-Path (Get-SuperAsked $Pipe)) { '; asked for on the next release' })" }
if (@($s.parts) -contains 'watcher') {
    $w = Read-Map (Join-Path $Pipe.State 'watcher.json')
    $found = if ($w.pid) { Get-Process -Id ([int]$w.pid) -ErrorAction SilentlyContinue }
    $running = $found -and [Math]::Abs(($found.StartTime.ToUniversalTime() - (Get-Utc $w.started)).TotalSeconds) -lt 2
    $task = Get-ScheduledTask -TaskPath $Pipe.TaskFolder -TaskName $Pipe.WatcherTask -ErrorAction SilentlyContinue
    "watcher:      $(if ($running) { "running (pid $($w.pid))" } else { 'not running' }); $(if ($task) { 'starts at sign-in' } else { "doesn't start at sign-in" })"
    $key = Join-Path $Pipe.State 'board-key.txt'
    if ($running -and (Test-Path $key)) { "dashboard:    http://127.0.0.1:$($s.board.port)/$((Get-Content $key -Raw).Trim())/" }
}
$ErrorActionPreference = 'Continue'
$q = @(git -C $Pipe.Root ls-remote $Pipe.Remote 'refs/tags/ready/*' 2>$null | ForEach-Object { ($_ -split '\s+')[1] -replace '^refs/tags/ready/', '' })
"queued:       $(if ($LASTEXITCODE) { "can't reach $($Pipe.Remote)" } elseif ($q.Count) { $q -join ', ' } else { 'nothing' })"
if (Test-Path $Pipe.History) { 'last runs:'; Get-Content $Pipe.History -Tail 5 | ForEach-Object { "  $_" } }
exit 0
