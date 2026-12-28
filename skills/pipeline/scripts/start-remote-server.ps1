# Remote Control server for parallel feature work: every session you start from the Claude mobile app or claude.ai/code gets
# its own git worktree and so runs as a Feature Worker (the project's CLAUDE.md). Off unless watcher.remoteControl is on.
#   remote
# - --no-create-session-in-dir: no session is made in the main checkout. One there would be the Release Coordinator, and
#   the watcher already plays that role.
# - watcher.capacity caps sessions at once: each can run builds of its own.
# - If the server exits (network drop, update), it restarts after a pause.
# - Stop it with "stop", never by killing it: a killed server stays registered and blocks restarts.
param([string]$PermissionMode = 'auto')
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')
$Pipe = Get-Pipeline; New-PipelineFolders $Pipe; Set-Location $Pipe.Root
if (-not $Pipe.Settings.watcher.remoteControl) { Write-Host 'Remote Control is off here (watcher.remoteControl in .claude/pipeline.json).'; exit 78 }
$log = Join-Path $Pipe.Logs 'remote-control.log'; $pidFile = Join-Path $Pipe.State 'remote-control.json'; $stopFile = Join-Path $Pipe.State 'stop-remote-control'
function Log([string]$m) { "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') $m" | Add-Content $log; Write-Host $m }
function Get-Stamp($process) { @{ pid = $process.Id; started = $process.StartTime.ToUniversalTime().ToString('o') } }

$mutex = [Threading.Mutex]::new($false, $Pipe.RemoteMutex)
try { $first = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $first = $true }
if (-not $first) { Write-Host "$($Pipe.Name)'s Remote Control server is already running."; exit 0 }
$claude = if ($Pipe.Settings.watcher.claude) { $Pipe.Settings.watcher.claude } else { (Get-Command claude -ErrorAction SilentlyContinue).Source }
if (-not $claude) { Log 'FATAL: claude is not on PATH.'; exit 1 }
$capacity = [int]$Pipe.Settings.watcher.capacity
Remove-Item $stopFile -ErrorAction SilentlyContinue
try {
    $delay = 15
    while ($true) {
        Log "Starting: claude remote-control --spawn worktree --permission-mode $PermissionMode --capacity $capacity (in $($Pipe.Root))"
        $started = Get-Date
        # Its own process on this console, so its id is known and "stop" can send it Ctrl+C.
        $server = Start-Process $claude -PassThru -NoNewWindow -ArgumentList 'remote-control', '--spawn', 'worktree', '--permission-mode', $PermissionMode,
            '--capacity', $capacity, '--no-create-session-in-dir', '--name', "`"$($Pipe.Name)`""
        $null = $server.Handle
        Save-Json $pidFile @{ script = (Get-Stamp (Get-Process -Id $PID)); server = (Get-Stamp $server) }
        $server.WaitForExit(); $code = $server.ExitCode
        if (Test-Path $stopFile) { Log "remote-control exited (code $code) on a stop request."; break }
        if ($code -eq 69) {
            # 69: the registration was refused because this folder is "already served": an earlier server here died without
            # deregistering (killed, crashed, power loss). Retrying won't clear it; deleting it will.
            Log ("REFUSED (69): a dead Remote Control for this folder is still registered. Find its environment (named " +
                "`"<machine>:$($Pipe.Name):xxxx`", not the desktop app's) and delete it at claude.ai/code. Retrying meanwhile.")
        }
        # A run that lasted a while was healthy: reset the back-off. Quick failures back off up to 10 minutes.
        if (((Get-Date) - $started).TotalMinutes -gt 10) { $delay = 15 } else { $delay = [Math]::Min($delay * 2, 600) }
        Log "remote-control exited (code $code). Restarting in $delay s."
        for ($s = 0; $s -lt $delay -and -not (Test-Path $stopFile); $s++) { Start-Sleep -Seconds 1 }
        if (Test-Path $stopFile) { Log 'Asked to stop.'; break }
    }
} finally { Remove-Item $pidFile, $stopFile -ErrorAction SilentlyContinue; $mutex.ReleaseMutex() }
exit 0
