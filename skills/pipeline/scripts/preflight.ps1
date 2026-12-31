# May an integration start in this checkout now? Prints "ready", or why not (exit 1). Changes nothing. The coordinator's
# step 0; the watcher asks the same before it starts Claude, so no run is spent finding out.
#   preflight [-Logs <this run's own log folder>]     without it, every run that isn't over counts as another
param([string]$Logs)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')
$Pipe = Get-Pipeline
$why = Get-NotReadyReason $Pipe
if (-not $why -and (Get-NormalPath (git rev-parse --show-toplevel).Trim()) -ne (Get-NormalPath $Pipe.Root)) { $why = 'this is a worktree, not the main checkout' }
if (-not $why -and $Logs -and -not (Test-Path $Logs -PathType Container)) { $why = "make the log folder $Logs first: a run by hand is known by it" }
# The watcher holds the lock for the run it started, and has looked for a run by hand itself. By hand, both must be clear.
if (-not $why -and $env:APP_PIPELINE_LOCK_HELD -ne $Pipe.Key) {
    New-PipelineFolders $Pipe
    $lock = Open-Lock $Pipe; if ($lock) { $lock.Dispose() } else { $why = 'an integration is already running' }
    if (-not $why) { $why = Get-HandRun $Pipe $Logs }
}
if ($why) { "not ready: $why"; exit 1 }
"ready: $($Pipe.Name), $($Pipe.Root), trunk $($Pipe.Trunk) on $($Pipe.Remote)"
