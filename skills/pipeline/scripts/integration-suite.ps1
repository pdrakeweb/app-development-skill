# The checks one integration needs, run by the coordinator on the trunk after merging a batch. The project says what its
# checks are and which changed paths need them (suite in .claude/pipeline.json); this decides, runs and reports.
#
# Only the checks the change can affect run. With -Base, the files changed between -Base and -Head pick them; a path no
# rule knows runs everything. Documents run nothing. Without -Base, or with -Full, everything runs.
#   <LogDir>/PLAN.txt     the checks, and why each file needs them
#   <LogDir>/RELEASE.txt  yes when the change reaches the app and the project's releases are on, otherwise no
#   <LogDir>/TESTS.txt    for a release: which device tests, why, and what is NOT tested (suite-map.ps1). When they passed, what did
#   <LogDir>/FAILED.txt   the step that failed, its log and why
#
# Exit codes: 0 passed (or nothing to run); 1 the change failed a check (send it back); 2 the machine's fault, not the
# change's (a check's own "infra" codes, or a guard). No feature is sent back for a 2.
#
# A check: @{ name; run; on; layer; in; infra; minutes; always }
#   run      one command line for PowerShell. Join commands with &&, so a failure in the first one counts.
#   on       release: only when this is a release. merge: only when it isn't. Left out: both.
#   layer    core, feature or super: a device test, only for releases, after everything else has passed (suite-map.ps1).
#   in       a feature suite that a core check's command runs itself, when PIPELINE_SUITES names it.
#   infra    exit codes that mean the machine failed, not the change ("any": every one, for a signing key check).
#   always   runs whenever anything runs, whatever the rules say.
# Its command can use {kit} and these variables: PIPELINE_LOGS, PIPELINE_BASE, PIPELINE_LEVEL, PIPELINE_VERSION,
# PIPELINE_PREVIOUS (the last release's kept files, if there are any), PIPELINE_ROOT, PIPELINE_TESTS (point, core or super),
# PIPELINE_SUITES (the feature suites that run, with commas) and PIPELINE_BUSY: a file it writes the reason to, before an infra
# code, when its device got too little of this computer. Then the run doesn't count, and the next waits (busy.ps1).
param(
    [Parameter(Mandatory)] [string]$LogDir,
    [string]$Base,
    [string]$Head = 'HEAD',
    [switch]$Full,
    [switch]$Release,        # the version is already written: build and check the release itself, so what passes is what ships
    [ValidateSet('', 'point', 'minor', 'major')] [string]$Level = '',
    [switch]$PlanOnly        # write PLAN.txt and RELEASE.txt, run nothing
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')
. (Join-Path $PSScriptRoot 'run-bounded.ps1'); . (Join-Path $PSScriptRoot 'suite-map.ps1'); . (Join-Path $PSScriptRoot 'busy.ps1')
$Pipe = Get-Pipeline
$top = (git rev-parse --show-toplevel).Trim(); Set-Location $top
New-Item -ItemType Directory -Force $LogDir | Out-Null
$LogDir = (Resolve-Path $LogDir).Path
Remove-Item (Join-Path $LogDir 'FAILED.txt'), (Join-Path $LogDir 'TESTS.txt') -ErrorAction SilentlyContinue

function Fail([int]$code, [string]$step, [string]$log, [string]$why) {
    "step: $step`nexit: $code`nlog: $log`nwhy: $why" | Set-Content (Join-Path $LogDir 'FAILED.txt')
    Write-Host "SUITE FAILED ($code) at '$step': $why. Log: $log"
    exit $code
}

$checks = @(Get-SuiteChecks $Pipe); $all = @($checks | ForEach-Object { $_.name }); $plain = @($checks | Where-Object { -not $_.layer } | ForEach-Object { $_.name })

function Get-Plan {
    if ($Full -or -not $Base) { return @{ checks = $plain; app = $true; reach = @(); lines = @("all checks ($(if ($Full) { '-Full' } else { 'no -Base' }))") } }
    # The release commit writes only the version: no reason to run what the change itself doesn't need.
    $upTo = if ($Release -and (git log -1 --format=%s $Head) -match '^Release v\d') { "$Head~1" } else { $Head }
    try { $reach = @(Get-Reach $Pipe $Base $upTo) } catch { Fail 2 'plan' '' $_.Exception.Message }
    $need = [Collections.Generic.HashSet[string]]::new(); $app = $false; $lines = @()
    foreach ($r in $reach) {
        foreach ($c in $r.Checks) { [void]$need.Add($c) }
        if ($r.App) { $app = $true }
        $its = @($r.Checks) + @($r.Suites | ForEach-Object { "suite:$_" })
        $lines += "$($r.File) -> $(if ($its.Count) { $its -join ',' } else { 'none' })$(if ($r.Why) { " ($($r.Why))" })"
    }
    if ($need.Count) { foreach ($c in $checks) { if ($c.always) { [void]$need.Add($c.name) } } }
    @{ checks = @($plain | Where-Object { $need.Contains($_) }); app = $app; reach = $reach; lines = $lines }
}

$plan = Get-Plan
$isRelease = $plan.app -and $Pipe.Settings.release.enabled
# The device tests, once the level is known. The super-suite is every check there is, whatever changed.
$tests = if ($Level -and $isRelease) { Select-Tests $Pipe $(if ($Full -or -not $Base) { @() } else { $plan.reach }) $Level (Test-Path (Get-SuperAsked $Pipe)) }
if ($tests.Tests -eq 'super') { $plan.checks = $plain }
$when = { param($c) if ($c.on) { " [on a $($c.on)]" } }
$named = @($checks | Where-Object { $plan.checks -contains $_.name } | ForEach-Object { "$($_.name)$(& $when $_)" })
$text = @("checks: $(if ($named.Count) { $named -join ', ' } else { 'none' })"
          "release: $(if ($isRelease) { 'yes' } elseif ($plan.app) { 'no (releases are off in .claude/pipeline.json)' } else { 'no' })"
          if ($tests) { "device tests: $(if ($tests.Run.Count) { $tests.Run -join ', ' } else { 'none' }) ($($tests.Why))" }
          '') + $plan.lines
$text | Set-Content (Join-Path $LogDir 'PLAN.txt')
$(if ($isRelease) { 'yes' } else { 'no' }) | Set-Content (Join-Path $LogDir 'RELEASE.txt')
if ($tests) { Format-Tests $tests | Set-Content (Join-Path $LogDir 'TESTS.txt') }
Write-Host ($text -join "`n")
if ($PlanOnly) { exit 0 }

$guard = Get-GuardReason $Pipe $top
if ($guard) { Fail 2 'guard' '' $guard }
if (-not $all.Count) { Fail 2 'plan' '' 'this project has no checks: set test, or suite.checks, in .claude/pipeline.json' }

$run = @($checks | Where-Object {
    if ($_.layer) { $Release -and $tests -and $tests.Run -contains $_.name -and -not $_.in }
    elseif ($plan.checks -notcontains $_.name) { $false }
    elseif ($_.on -eq 'release') { [bool]$Release } elseif ($_.on -eq 'merge') { -not $Release } else { $true }
} | Sort-Object { Get-LayerRank $_ } -Stable)
if (-not $run.Count) { Write-Host 'SUITE PASSED (nothing to run: no change reaches a check)'; exit 0 }

$previous = @(Get-ChildItem $Pipe.Releases -Directory -Filter 'v*' -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^v\d+\.\d+\.\d+$' } | Sort-Object { [version]$_.Name.Substring(1) })
$env:PIPELINE_LOGS = $LogDir; $env:PIPELINE_BASE = $Base; $env:PIPELINE_LEVEL = $Level; $env:PIPELINE_ROOT = $top
$env:PIPELINE_VERSION = Get-VersionAt $Pipe 'HEAD'; $env:PIPELINE_PREVIOUS = if ($previous.Count) { $previous[-1].FullName } else { '' }
$env:PIPELINE_TESTS = "$($tests.Tests)"; $env:PIPELINE_SUITES = "$($tests.Suites -join ',')"
$busyFile = Join-Path $LogDir 'BUSY.txt'; $env:PIPELINE_BUSY = $busyFile
$n = 0; $began = Get-Date
foreach ($c in $run) {
    $n++; $log = Join-Path $LogDir ('{0:D2}-{1}.log' -f $n, $c.name)
    Write-Host "== $($c.name)"
    Remove-Item $busyFile -ErrorAction SilentlyContinue
    $minutes = if ($c.minutes) { [double]$c.minutes } else { 60 }
    $code = Invoke-CommandLine (Expand-Command $Pipe $c.run) $top $log $minutes $c.priority
    if ($code -eq 0) { continue }
    Get-Content $log -Tail 25 -ErrorAction SilentlyContinue | Write-Host
    $infra = "$($c.infra)" -eq 'any' -or @($c.infra | ForEach-Object { "$_" }) -contains "$code"
    $why = if ($code -eq 124) { "it ran past $minutes minutes and was stopped" } else { "exit code $code" }
    # Only with an infra code: a check that saw the app crash sends the change back however busy the computer was.
    if ($infra -and (Test-Path $busyFile)) {
        $said = "$(Get-Content $busyFile -Raw)".Trim(); $why += ": $said"
        # Only the watcher's own runs: a worker trying the suite doesn't hold the queue.
        if ($env:APP_PIPELINE_LOCK_HELD -eq $Pipe.Key) { New-PipelineFolders $Pipe; Set-BusyMark (Join-Path $Pipe.State 'busy.json') $said }
    }
    Fail $(if ($infra) { 2 } else { 1 }) $c.name $log $why
}
# A part is never called the whole.
if ($tests -and $Release) {
    $passed = switch ($tests.Tests) { 'super' { 'the super-suite' } 'point' { 'the checks, and no device test' }
        default { "$(if (@($checks | Where-Object { $_.layer -eq 'core' }).Count) { 'the core test' } else { 'the checks' })$(if ($tests.Suites.Count) { ", and the suites $($tests.Suites -join ', ')" })" } }
    "version: $env:PIPELINE_VERSION", "passed: $passed" | Add-Content (Join-Path $LogDir 'TESTS.txt')
}
Write-Host "SUITE PASSED in $([Math]::Round(((Get-Date) - $began).TotalMinutes, 1)) min: $(@($run | ForEach-Object { $_.name }) -join ', ')"
exit 0
