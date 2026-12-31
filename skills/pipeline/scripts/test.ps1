# The project's whole test suite (test in .claude/pipeline.json), in the checkout you're in. Prints one line when it
# passes, or the end of the log when it doesn't. The full output is in the log it names.
param([int]$Minutes = 60)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1'); . (Join-Path $PSScriptRoot 'run-bounded.ps1')
$Pipe = Get-Pipeline; New-PipelineFolders $Pipe
if (-not $Pipe.Settings.test) { Write-Host 'No test command: set test in .claude/pipeline.json.'; exit 78 }
$top = (git rev-parse --show-toplevel).Trim()
$guard = Get-GuardReason $Pipe $top; if ($guard) { Write-Host "NOT RUN: $guard."; exit 2 }
$log = Join-Path $Pipe.Logs "test-$(Get-SafeName (Split-Path $top -Leaf)).log"; $began = Get-Date
$code = Invoke-CommandLine (Expand-Command $Pipe $Pipe.Settings.test) $top $log $Minutes
$took = [int]((Get-Date) - $began).TotalSeconds
if ($code -eq 0) { "PASS (${took}s): $(@(Get-Content $log | Where-Object { $_.Trim() }) | Select-Object -Last 1)"; exit 0 }
"FAIL (exit $code, ${took}s)"; Get-Content $log -Tail 40; "Full log: $log"
exit $code
