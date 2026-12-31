# Runs a worker's test on devices, and makes way for an integration: the two would starve each other, and a starved release test
# costs everyone's queue a run.
#   yield -Run "<command line>" [-Cleanup "<command line>"]
# Refuses to start while an integration runs. When one starts meanwhile, stops the command and everything it started.
# -Cleanup always runs at the end: stopping the devices, which may outlive the command that started them.
# Exit code: the command's own, or 2 when it made way or didn't start (not the change's fault: run it again).
param([Parameter(Mandatory)] [string]$Run, [string]$Cleanup, [double]$Every = 5)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')
$Pipe = Get-Pipeline
$busy = Get-Integration $Pipe
if ($busy) { "NOT STARTED: $busy. Wait for it to end, then run it again."; exit 2 }
function Start-Line([string]$line) {
    $code = "`$ErrorActionPreference = 'Stop'; `$global:LASTEXITCODE = 0`ntry { & {`n$line`n}; exit `$LASTEXITCODE } catch { Write-Host `"`$_`"; exit 1 }"
    $i = [Diagnostics.ProcessStartInfo]::new((Get-Process -Id $PID).Path); $i.UseShellExecute = $false; $i.WorkingDirectory = (Get-Location).Path
    foreach ($a in '-NoProfile', '-NonInteractive', '-OutputFormat', 'Text', '-EncodedCommand', [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($code))) { $i.ArgumentList.Add($a) }
    [Diagnostics.Process]::Start($i)
}
$p = $null; $exit = 2
try {
    $p = Start-Line (Expand-Command $Pipe $Run)
    while (-not $p.WaitForExit([int]($Every * 1000))) { $busy = Get-Integration $Pipe; if ($busy) { break } }
    if ($busy) { "MADE WAY: $busy. This says nothing about the change: run it again afterwards." } else { $exit = $p.ExitCode }
} finally {
    if ($p -and -not $p.HasExited) { $p.Kill($true); $p.WaitForExit() }
    if ($Cleanup) { (Start-Line (Expand-Command $Pipe $Cleanup)).WaitForExit() }
}
exit $exit
