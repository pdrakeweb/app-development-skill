# Starts this project's watcher at Windows sign-in, hidden, as you (not elevated); and its Remote Control server when
# watcher.remoteControl is on. Nothing starts at sign-in until this is run with -On.
#   autostart              what is registered now
#   autostart -On          register, or update; -StartNow starts them too, once an old one is gone, and checks that one runs
#   autostart -Off         stop them and remove the tasks
# The tasks run the project's launcher, not a script inside the plugin, so a plugin update can't leave them pointing at a
# folder that's gone. Their names carry this project's key, so two projects never share one.
# If registering fails with "Access is denied", run the same command from an elevated PowerShell. The tasks still run as you.
param([switch]$On, [switch]$Off, [switch]$StartNow)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')
$Pipe = Get-Pipeline; New-PipelineFolders $Pipe
$folder = $Pipe.TaskFolder; $both = [ordered]@{ $Pipe.WatcherTask = 'watch'; $Pipe.RemoteTask = 'remote' }
function Get-Mine([string]$name) { Get-ScheduledTask -TaskPath $folder -TaskName $name -ErrorAction SilentlyContinue }

if ($Off) {
    & (Join-Path $PSScriptRoot 'stop-services.ps1')    # a clean stop: Remote Control deregisters, no merge is cut short
    foreach ($name in $both.Keys) { if (Get-Mine $name) { Unregister-ScheduledTask -TaskPath $folder -TaskName $name -Confirm:$false; Write-Host "Removed $folder$name" } }
    # The folder too. Windows refuses while another project has a task in it, which is right.
    try { $s = New-Object -ComObject Schedule.Service; $s.Connect(); $s.GetFolder('\').DeleteFolder($folder.Trim('\'), 0) } catch { }
    exit 0
}
if (-not $On) {
    foreach ($name in $both.Keys) { $t = Get-Mine $name; Write-Host "$name`: $(if ($t) { $t.State } else { 'not registered' })" }
    exit 0
}
if (-not (Test-Path $Pipe.Launcher)) { throw "Missing $($Pipe.Launcher): run setup first." }
# The name on PATH, not this process's own file: a PowerShell from the Store runs from a folder with its version in the name,
# which is gone after its next update.
$pwsh = (Get-Command pwsh).Source
$user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
$failed = $false
foreach ($name in $both.Keys) {
    if ($both[$name] -eq 'remote' -and -not $Pipe.Settings.watcher.remoteControl) { continue }
    # conhost --headless gives the script a console with no window. Plain "pwsh -WindowStyle Hidden" isn't enough on
    # Windows 11: the default terminal takes the console over and opens a visible window.
    $action = New-ScheduledTaskAction -Execute (Join-Path $env:windir 'System32\conhost.exe') -WorkingDirectory $Pipe.Root `
        -Argument "--headless `"$pwsh`" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$($Pipe.Launcher)`" $($both[$name])"
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User $user
    $trigger.Delay = 'PT1M'   # let the desktop settle first
    $settings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew `
        -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -RestartCount 5 -RestartInterval (New-TimeSpan -Minutes 1)
    $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
    Register-ScheduledTask -TaskPath $folder -TaskName $name -Action $action -Trigger $trigger -Settings $settings `
        -Principal $principal -Description "$($Pipe.Root): $($both[$name])" -Force | Out-Null
    Write-Host "Registered $folder$name"
    if ($StartNow) {
        $r = Start-Once { (Get-Mine $name).State } {
            if ($both[$name] -eq 'remote') { Get-Noted (Read-Map (Join-Path $Pipe.State 'remote-control.json')).script } else { Get-Noted (Read-Map (Join-Path $Pipe.State 'watcher.json')) }
        } { Start-ScheduledTask -TaskPath $folder -TaskName $name }
        Write-Host "  $($r.Text)"; if (-not $r.Ok) { $failed = $true }
    }
}
Write-Host "Logs: $($Pipe.Logs)"
if ($failed) { exit 1 }
