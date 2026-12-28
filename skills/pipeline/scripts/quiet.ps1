<#
  Run any command, keep its full output in a log, print only a short verdict.
    quiet python -m unittest -v
    quiet -Name lint npm run lint
  Success: one line (exit code, seconds, last non-empty line, e.g. unittest's "Ran 12 tests ... OK").
  Failure: the lines around errors (Traceback, FAIL, ERROR, "error:", "e: ") capped at 40, else the last 15 lines.
  Full output: <main checkout>/.pipeline/logs/quiet-<name>.log. Exit code is the command's own.
#>
# Plain $args on purpose: a param block would swallow flags such as python's -I.
$Name = ''; $MaxLines = 40; $Command = @($args)
if ($Command.Count -ge 2 -and $Command[0] -eq '-Name') { $Name = $Command[1]; $Command = @($Command | Select-Object -Skip 2) }
if (-not $Command) { 'usage: quiet [-Name n] <command> [args]'; exit 64 }
if (-not $Name) { $Name = ([IO.Path]::GetFileNameWithoutExtension($Command[-1]) -replace '[^\w.-]', '_') }
. (Join-Path $PSScriptRoot 'common.ps1')
$Pipe = Get-Pipeline
$log = Join-Path $Pipe.Logs "quiet-$(Get-SafeName (Split-Path (git rev-parse --show-toplevel) -Leaf))-$Name.log"   # one per worktree
New-Item -ItemType Directory -Force (Split-Path $log) | Out-Null
$t = Get-Date
$exe = $Command[0]; $rest = @($Command | Select-Object -Skip 1)
# Whatever the command leaves running (Gradle's daemon) must not inherit this script's output: a caller that pipes it would
# wait for that process to end.
if ($IsWindows -or $env:OS -eq 'Windows_NT') {
  $std = Add-Type -PassThru -Namespace AppPipeline -Name Std -MemberDefinition @"
[DllImport("kernel32.dll")] public static extern IntPtr GetStdHandle(int n);
[DllImport("kernel32.dll")] public static extern bool SetHandleInformation(IntPtr h, uint mask, uint flags);
"@
  foreach ($n in -11, -12) { [void]$std::SetHandleInformation($std::GetStdHandle($n), 1, 0) }  # stdout, stderr: clear HANDLE_FLAG_INHERIT
}
& $exe @rest *> $log
$code = $LASTEXITCODE
$secs = [int]((Get-Date) - $t).TotalSeconds
$all = @(Get-Content $log | Where-Object { $_.Trim() })
if ($code -eq 0) {
  "OK (exit 0, ${secs}s): $($all | Select-Object -Last 1)"
} else {
  "FAILED (exit $code, ${secs}s)"
  $hit = @($all | Select-String -Pattern 'Traceback|^(FAIL|ERROR)\b|error:|^e: |Exception|AssertionError' | Select-Object -First $MaxLines)
  if ($hit) { $hit | ForEach-Object { $_.Line.Trim() } } else { $all | Select-Object -Last 15 }
  "Full log: $log"
}
exit $code
