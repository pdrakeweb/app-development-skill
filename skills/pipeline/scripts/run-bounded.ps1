# Runs a command that may leave a background process behind (Gradle's daemon), for the release watcher. Dot-source it.
# Piping such a command waits for everything that inherited the pipe, so a finished test run once held the
# watcher for half an hour. This writes to a file, waits for the command itself and no longer, and gives up after
# $minutes. Returns the exit code, or 124 when it was stopped for taking too long.
# $priority: "idle" for a build. The watcher runs at BelowNormal, and so do the devices a test runs on, any project's: a build at
# the same priority takes half of what they need.
function Invoke-Bounded([string]$file, [string[]]$arguments, [string]$dir, [string]$log, [double]$minutes, [string]$priority) {
    $quoted = @($arguments | ForEach-Object { if ($_ -match '\s') { "`"$_`"" } else { $_ } })
    $p = Start-Process -FilePath $file -ArgumentList $quoted -WorkingDirectory $dir -PassThru -NoNewWindow `
        -RedirectStandardOutput $log -RedirectStandardError "$log.err"
    $null = $p.Handle   # keeps the exit code readable after the process ends
    if ($priority) { try { $p.PriorityClass = $priority } catch { if (-not $p.HasExited) { Add-Content "$log.priority" "Not at $priority priority: $($_.Exception.Message)" } } }
    if (-not $p.WaitForExit([int]($minutes * 60000))) {
        try { $p.Kill($true) } catch { }
        Add-Content "$log.err" "Stopped after $minutes minutes."
        return 124
    }
    $p.ExitCode
}

# One command line from a project's settings, run in a PowerShell of its own with its output in $log. The exit code is the
# command's. A command that isn't there, or any PowerShell error, is exit 1: never a quiet pass.
# -OutputFormat Text: a command given this way otherwise writes to the log as XML, with the computer's and the user's name in it.
function Invoke-CommandLine([string]$line, [string]$dir, [string]$log, [double]$minutes, [string]$priority) {
    $code = "`$ErrorActionPreference = 'Stop'; `$ProgressPreference = 'SilentlyContinue'; `$global:LASTEXITCODE = 0`n" +
        "try { & {`n$line`n}; exit `$LASTEXITCODE } catch { Write-Host `"`$_`"; exit 1 }"
    $enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($code))
    $exit = Invoke-Bounded (Get-Process -Id $PID).Path @('-NoProfile', '-NonInteractive', '-OutputFormat', 'Text', '-EncodedCommand', $enc) $dir $log $minutes $priority
    if (Test-Path "$log.priority") { Get-Content "$log.priority" | Add-Content $log; Remove-Item "$log.priority" }
    if ((Test-Path "$log.err") -and (Get-Item "$log.err").Length) { Get-Content "$log.err" | Add-Content $log }
    Remove-Item "$log.err" -ErrorAction SilentlyContinue
    $exit
}
