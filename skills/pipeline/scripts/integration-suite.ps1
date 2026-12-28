# The checks one integration needs, run by the coordinator on the trunk after merging a batch. The project says what its
# checks are and which changed paths need them (suite in .claude/pipeline.json); this decides, runs and reports.
#
# Only the checks the change can affect run. With -Base, the files changed between -Base and -Head pick them; a path no
# rule knows runs everything. Documents run nothing. Without -Base, or with -Full, everything runs.
#   <LogDir>/PLAN.txt     the checks, and why each file needs them
#   <LogDir>/RELEASE.txt  yes when the change reaches the app and the project's releases are on, otherwise no
#   <LogDir>/FAILED.txt   the step that failed, its log and why
#
# Exit codes: 0 passed (or nothing to run); 1 the change failed a check (send it back); 2 the machine's fault, not the
# change's (a check's own "infra" codes, or a guard). No feature is sent back for a 2.
#
# A check: @{ name; run; on; levels; infra; minutes; always }
#   run      one command line for PowerShell. Join commands with &&, so a failure in the first one counts.
#   on       release: only when this is a release. merge: only when it isn't. Left out: both.
#   levels   only on releases of these levels, after everything else has passed: the long suites go here.
#   infra    exit codes that mean the machine failed, not the change ("any": every one, for a signing key check).
#   always   runs whenever anything runs, whatever the rules say.
# Its command can use {kit} and these variables: PIPELINE_LOGS, PIPELINE_BASE, PIPELINE_LEVEL, PIPELINE_VERSION,
# PIPELINE_PREVIOUS (the last release's kept files, if there are any) and PIPELINE_ROOT.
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
. (Join-Path $PSScriptRoot 'run-bounded.ps1')
$Pipe = Get-Pipeline
$top = (git rev-parse --show-toplevel).Trim(); Set-Location $top
New-Item -ItemType Directory -Force $LogDir | Out-Null
$LogDir = (Resolve-Path $LogDir).Path
Remove-Item (Join-Path $LogDir 'FAILED.txt') -ErrorAction SilentlyContinue
$suite = $Pipe.Settings.suite

function Fail([int]$code, [string]$step, [string]$log, [string]$why) {
    "step: $step`nexit: $code`nlog: $log`nwhy: $why" | Set-Content (Join-Path $LogDir 'FAILED.txt')
    Write-Host "SUITE FAILED ($code) at '$step': $why. Log: $log"
    exit $code
}

# Only the test command, when the project hasn't said more.
$checks = @($suite.checks | Where-Object { $_ })
if (-not $checks.Count -and $Pipe.Settings.test) { $checks = @(@{ name = 'tests'; run = $Pipe.Settings.test }) }
$all = @($checks | ForEach-Object { $_.name })
# The project's rules first, then these. The first match wins, so order matters: a Markdown file the app itself reads
# needs a rule of its own above the one for documents.
$rules = @($suite.rules | Where-Object { $_ }) + @(
    # Only what is surely a document. Text files and pictures aren't: requirements.txt or an icon can break the app.
    @{ match = '\.md$|(^|/)LICENSE(\.txt)?$'; checks = @(); app = $false; why = 'a document' }
    @{ match = '^(docs|\.claude|\.github|\.vscode)/|^\.(gitignore|gitattributes|editorconfig|worktreeinclude)$'; checks = @(); app = $false; why = 'documents, pipeline or repository settings' }
)

function Get-Plan {
    if ($Full -or -not $Base) { return @{ checks = $all; app = $true; lines = @("all checks ($(if ($Full) { '-Full' } else { 'no -Base' }))") } }
    # The release commit writes only the version: no reason to run what the change itself doesn't need.
    $upTo = if ($Release -and (git log -1 --format=%s $Head) -match '^Release v\d') { "$Head~1" } else { $Head }
    $files = @(git diff --name-only "$Base" "$upTo")
    if ($LASTEXITCODE -ne 0) { Fail 2 'plan' '' "git diff $Base $Head failed" }
    $need = [Collections.Generic.HashSet[string]]::new(); $app = $false; $lines = @()
    foreach ($f in $files) {
        $rule = $rules | Where-Object { $f -match $_.match } | Select-Object -First 1
        if (-not $rule) { $rule = @{ checks = $all; app = $true; why = 'no rule for this path: everything' } }
        $its = @(@($rule.checks) | Where-Object { $_ })
        foreach ($c in $its) { [void]$need.Add($c) }
        if ($rule.app) { $app = $true }
        $lines += "$f -> $(if ($its.Count) { $its -join ',' } else { 'none' })$(if ($rule.why) { " ($($rule.why))" })"
    }
    if ($need.Count) { foreach ($c in $checks) { if ($c.always) { [void]$need.Add($c.name) } } }
    @{ checks = @($all | Where-Object { $need.Contains($_) }); app = $app; lines = $lines }
}

$plan = Get-Plan
$isRelease = $plan.app -and $Pipe.Settings.release.enabled
$when = { param($c) if ($c.levels) { " [$(@($c.levels) -join '/') releases]" } elseif ($c.on) { " [on a $($c.on)]" } }
$named = @($checks | Where-Object { $plan.checks -contains $_.name } | ForEach-Object { "$($_.name)$(& $when $_)" })
$text = @("checks: $(if ($named.Count) { $named -join ', ' } else { 'none' })"
          "release: $(if ($isRelease) { 'yes' } elseif ($plan.app) { 'no (releases are off in .claude/pipeline.json)' } else { 'no' })", '') + $plan.lines
$text | Set-Content (Join-Path $LogDir 'PLAN.txt')
$(if ($isRelease) { 'yes' } else { 'no' }) | Set-Content (Join-Path $LogDir 'RELEASE.txt')
Write-Host ($text -join "`n")
if ($PlanOnly) { exit 0 }

$guard = Get-GuardReason $Pipe $top
if ($guard) { Fail 2 'guard' '' $guard }
if (-not $all.Count) { Fail 2 'plan' '' 'this project has no checks: set test, or suite.checks, in .claude/pipeline.json' }

# The long suites last: they cost the most, and there's no use in one after a quick check has failed.
$run = @($checks | Where-Object { $plan.checks -contains $_.name } | Where-Object {
    if ($_.levels) { $Release -and @($_.levels) -contains $Level } elseif ($_.on -eq 'release') { [bool]$Release } elseif ($_.on -eq 'merge') { -not $Release } else { $true }
} | Sort-Object { [bool]$_.levels } -Stable)
if (-not $run.Count) { Write-Host 'SUITE PASSED (nothing to run: no change reaches a check)'; exit 0 }

$previous = @(Get-ChildItem $Pipe.Releases -Directory -Filter 'v*' -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^v\d+\.\d+\.\d+$' } | Sort-Object { [version]$_.Name.Substring(1) })
$env:PIPELINE_LOGS = $LogDir; $env:PIPELINE_BASE = $Base; $env:PIPELINE_LEVEL = $Level; $env:PIPELINE_ROOT = $top
$env:PIPELINE_VERSION = Get-VersionAt $Pipe 'HEAD'; $env:PIPELINE_PREVIOUS = if ($previous.Count) { $previous[-1].FullName } else { '' }
$n = 0; $began = Get-Date
foreach ($c in $run) {
    $n++; $log = Join-Path $LogDir ('{0:D2}-{1}.log' -f $n, $c.name)
    Write-Host "== $($c.name)"
    $minutes = if ($c.minutes) { [double]$c.minutes } else { 60 }
    $code = Invoke-CommandLine (Expand-Command $Pipe $c.run) $top $log $minutes
    if ($code -eq 0) { continue }
    Get-Content $log -Tail 25 -ErrorAction SilentlyContinue | Write-Host
    $infra = "$($c.infra)" -eq 'any' -or @($c.infra | ForEach-Object { "$_" }) -contains "$code"
    $why = if ($code -eq 124) { "it ran past $minutes minutes and was stopped" } else { "exit code $code" }
    Fail $(if ($infra) { 2 } else { 1 }) $c.name $log $why
}
Write-Host "SUITE PASSED in $([Math]::Round(((Get-Date) - $began).TotalMinutes, 1)) min: $(@($run | ForEach-Object { $_.name }) -join ', ')"
exit 0
