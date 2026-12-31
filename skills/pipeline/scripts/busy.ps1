# A run whose tests got too little of this computer says nothing about the change. Dot-source it. Such a run doesn't use up one of
# a branch's attempts, and the next waits until the computer is calmer. The mark is the suite's, when a check ends with one of its
# "infra" codes and has written why to the file PIPELINE_BUSY names: only the check knows whether its device was starved.
$BusyRuns = 3        # after this many for one commit they count again: a computer that is always busy can't burn tokens for ever
$BusyHours = 6       # the longest wait for a calmer one

function Set-BusyMark([string]$File, [string]$Why, [datetime]$Now = (Get-Date)) { Save-Json $File @{ at = $Now.ToUniversalTime().ToString('o'); why = $Why; calm = 0 } }
function Test-BusyMark([string]$File, [datetime]$Since) { (Test-Path $File) -and (Get-Utc (Read-Json $File).at) -ge $Since.ToUniversalTime() }

# Whether a run for this commit doesn't count. $Tries remembers how many haven't.
function Test-FreeRetry([Collections.IDictionary]$Tries, [string]$Key, [string]$Outcome, [bool]$Busy) {
    if ($Outcome -ne 'infra' -or -not $Busy -or [int]$Tries[$Key] -ge $BusyRuns) { return $false }
    $Tries[$Key] = [int]$Tries[$Key] + 1
    $true
}

# Why the next run waits, or nothing. $IsBusy is asked only while there's a mark. Two calm looks in a row, a poll apart, or
# $BusyHours end the wait and take the mark away. The count is in the file, so a watcher that starts again goes on with it.
function Get-BusyHold([string]$File, [scriptblock]$IsBusy, [datetime]$Now = (Get-Date)) {
    if (-not (Test-Path $File)) { return }
    $m = Read-Json $File
    if ($Now.ToUniversalTime() -lt (Get-Utc $m.at).AddHours($BusyHours)) {
        $m.calm = if (& $IsBusy) { 0 } else { [int]$m.calm + 1 }
        if ($m.calm -lt 2) { Save-Json $File $m; return "the last run got too little of this computer ($($m.why)), and it isn't calm yet" }
    }
    Remove-Item $File
}

# Busy: over $Percent of the processors in use, or under $Gb of memory free. On Windows memory counts twice, what's free and what
# can still be promised: a computer can have the first and be out of the second.
function Test-ComputerBusy([double]$Percent, [double]$Gb) {
    if ($IsWindows) {
        $used = (1..3 | ForEach-Object { Start-Sleep 1; (Get-CimInstance Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'").PercentProcessorTime } | Measure-Object -Average).Average
        $o = Get-CimInstance Win32_OperatingSystem; $free = [Math]::Min($o.FreePhysicalMemory, $o.FreeVirtualMemory) / 1MB
    } elseif (Test-Path /proc/loadavg) {
        $used = 100 * [double]((Get-Content /proc/loadavg) -split ' ')[0] / [Environment]::ProcessorCount
        $free = [double]([regex]::Match((Get-Content /proc/meminfo -Raw), 'MemAvailable:\s+(\d+)').Groups[1].Value) / 1MB
    } else { return $false }      # no way to tell: go on, as before there was a mark
    $used -gt $Percent -or $free -lt $Gb
}
