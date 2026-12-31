# Stops this project's background services cleanly, and only this project's: each writes down its own process id, so
# another project's watcher is never touched. Start them again with "autostart -On -StartNow", or by signing in.
#   stop [-Only RemoteControl|Watcher]
#
# Don't use Stop-ScheduledTask or Stop-Process for these:
# - Remote Control must exit through Ctrl+C so it deregisters its environment. Killed, it stays registered and every new
#   one in this folder is refused ("already served") until it is deleted.
# - The watcher may be mid-merge on the trunk. This takes the integration lock first, so it waits for a running
#   integration to finish (up to -WaitMinutes), then asks the watcher to end while it's idle.
# - Stop-ScheduledTask only ends the task's headless console host; the scripts under it keep running, for seconds or for good.
param([ValidateSet('All', 'RemoteControl', 'Watcher')] [string]$Only = 'All', [int]$WaitMinutes = 45)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')
$Pipe = Get-Pipeline; New-PipelineFolders $Pipe

# Delivers Ctrl+C to every process on the console that $consolePid is attached to. Runs in a separate hidden pwsh
# because a process must leave its own console to attach to another.
function Send-CtrlC([int]$consolePid) {
    $code = @"
Add-Type @'
using System; using System.Runtime.InteropServices;
public static class Ctl {
  [DllImport("kernel32.dll", SetLastError=true)] public static extern bool FreeConsole();
  [DllImport("kernel32.dll", SetLastError=true)] public static extern bool AttachConsole(uint pid);
  [DllImport("kernel32.dll", SetLastError=true)] public static extern bool SetConsoleCtrlHandler(IntPtr h, bool add);
  [DllImport("kernel32.dll", SetLastError=true)] public static extern bool GenerateConsoleCtrlEvent(uint ev, uint grp);
}
'@
[void][Ctl]::FreeConsole()
if (-not [Ctl]::AttachConsole($consolePid)) { exit 2 }
[void][Ctl]::SetConsoleCtrlHandler([IntPtr]::Zero, `$true)   # this helper ignores the Ctrl+C it sends
if (-not [Ctl]::GenerateConsoleCtrlEvent(0, 0)) { exit 3 }
Start-Sleep -Milliseconds 500
exit 0
"@
    $enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($code))
    (Start-Process (Get-Process -Id $PID).Path -ArgumentList '-NoProfile', '-NonInteractive', '-EncodedCommand', $enc -WindowStyle Hidden -PassThru -Wait).ExitCode
}

function Stop-RemoteControl {
    $file = Join-Path $Pipe.State 'remote-control.json'; $note = Read-Map $file
    $server = Get-Noted $note.server; $script = Get-Noted $note.script
    if (-not $server -and -not $script) { Write-Host 'Remote Control: not running.'; return }
    New-Item -ItemType File -Force (Join-Path $Pipe.State 'stop-remote-control') | Out-Null     # and don't start it again
    if ($server) {
        Write-Host "Remote Control: sending Ctrl+C to pid $($server.Id)..."
        foreach ($try in 1..2) {             # a second Ctrl+C in case the first only asks to confirm
            $r = Send-CtrlC $server.Id
            if ($r -ne 0) { Write-Host "  couldn't reach its console (helper exit $r)."; break }
            if ($server.WaitForExit(20000)) { break }
        }
        if (-not $server.HasExited) {
            Write-Warning "Remote Control pid $($server.Id) didn't exit on Ctrl+C. Not killing it: killed, it stays registered and blocks the next start. Close it from claude.ai/code, or stop it by hand."
            return
        }
        Write-Host '  exited cleanly (its environment is deregistered).'
    }
    # The script around it holds nothing that needs a clean exit.
    if ($script -and -not $script.WaitForExit(10000)) { Stop-Process -Id $script.Id -Force -ErrorAction SilentlyContinue }
    Remove-Item $file -ErrorAction SilentlyContinue
}

function Test-Again { $f = Get-Item (Join-Path $Pipe.State 'watcher-again') -ErrorAction SilentlyContinue; $f -and $f.LastWriteTime -gt (Get-Date).AddSeconds(-60) }
function Stop-Watcher {
    $file = Join-Path $Pipe.State 'watcher.json'
    # Between the two halves of its own restart there is none for some seconds, and then there is one again (watcher-again, written
    # before the old note goes and removed once the new one is there). The last look is for one that came up in between.
    while (-not ($watcher = Get-Noted (Read-Map $file)) -and (Test-Again)) { Start-Sleep -Milliseconds 300 }
    if (-not $watcher) { $watcher = Get-Noted (Read-Map $file) }
    if (-not $watcher) { Write-Host 'Release watcher: not running.'; return }
    $deadline = (Get-Date).AddMinutes($WaitMinutes); $lock = $null; $said = $false
    while (-not ($lock = Open-Lock $Pipe)) {
        if (-not $said) { Write-Host "Release watcher: an integration is running; waiting up to $WaitMinutes min for it to finish..."; $said = $true }
        if ((Get-Date) -gt $deadline) { Write-Warning 'Release watcher: the integration is still running; left it alone. Run this again later.'; return }
        Start-Sleep 2
    }
    try {
        # Holding the lock, the watcher can't start an integration, so it's safe to end it. Asked first; ended if it hangs.
        New-Item -ItemType File -Force (Join-Path $Pipe.State 'stop-watcher') | Out-Null
        if ($watcher.WaitForExit(90000)) { Write-Host "Release watcher (pid $($watcher.Id)) stopped." }
        else { Stop-Process -Id $watcher.Id -Force; Remove-Item $file -ErrorAction SilentlyContinue; Write-Host "Release watcher (pid $($watcher.Id)) didn't answer, so it was ended while idle." }
    } finally { $lock.Dispose() }
    if (Test-Again) { Stop-Watcher }     # it had just decided to start again: end that one too
}

if ($Only -in 'All', 'RemoteControl') { Stop-RemoteControl }
if ($Only -in 'All', 'Watcher') { Stop-Watcher }
