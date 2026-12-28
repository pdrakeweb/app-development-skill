# May an integration start in this checkout now? Prints "ready", or why not (exit 1). Changes nothing. The coordinator's
# step 0; the watcher asks the same before it starts Claude, so no run is spent finding out.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')
$Pipe = Get-Pipeline
$why = Get-NotReadyReason $Pipe
if (-not $why -and (Get-NormalPath (git rev-parse --show-toplevel).Trim()) -ne (Get-NormalPath $Pipe.Root)) { $why = 'this is a worktree, not the main checkout' }
# The watcher holds the lock for the run it started. By hand, it must be free.
if (-not $why -and $env:APP_PIPELINE_LOCK_HELD -ne $Pipe.Key) {
    New-PipelineFolders $Pipe
    $lock = Open-Lock $Pipe; if ($lock) { $lock.Dispose() } else { $why = 'an integration is already running' }
}
if ($why) { "not ready: $why"; exit 1 }
"ready: $($Pipe.Name), $($Pipe.Root), trunk $($Pipe.Trunk) on $($Pipe.Remote)"
