# Which device tests a release runs, and when all of them last passed. The suite decides by the same functions; this explains
# and records. Layers and rules: suite-map.ps1 and references/settings.md.
#   tests -Base <commit> -Level point|minor|major [-Head HEAD]   what a release from there would run, and why
#   tests -Passed -LogDir <the suite's log folder>               after a release is pushed: records a super-suite that passed, and
#                                                                takes back the owner's request for one. Anything less: says so
#   tests -Last                                                  when the super-suite last passed
param(
    [string]$Base,
    [string]$Head = 'HEAD',
    [ValidateSet('point', 'minor', 'major')] [string]$Level = 'minor',
    [string]$LogDir,
    [switch]$Passed,
    [switch]$Last
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1'); . (Join-Path $PSScriptRoot 'suite-map.ps1')
$Pipe = Get-Pipeline
if ($Last) { Get-SuperLast $Pipe; exit 0 }
if ($Passed) {
    if (-not $LogDir) { 'Give -LogDir, the folder the suite wrote to.'; exit 64 }
    $said = @(Get-Content (Join-Path $LogDir 'TESTS.txt') -ErrorAction SilentlyContinue)
    if ($said -notcontains 'passed: the super-suite') { 'Not a super-suite: nothing to record.'; exit 0 }
    $version = "$($said -match '^version: ')" -replace '^version: '
    New-PipelineFolders $Pipe
    Save-Json (Join-Path $Pipe.State 'super-suite.json') @{ version = $version; at = (Get-Date).ToUniversalTime().ToString('o') }
    Remove-Item (Get-SuperAsked $Pipe) -Force -ErrorAction SilentlyContinue
    "Recorded: the super-suite passed on v$version."; exit 0
}
if (-not $Base) { 'Give -Base and -Level, or -Last, or -Passed with -LogDir.'; exit 64 }
$t = Select-Tests $Pipe @(Get-Reach $Pipe $Base $Head) $Level (Test-Path (Get-SuperAsked $Pipe))
if (-not $t) { 'This project has no check with a layer, so no device tests to choose.'; exit 0 }
Format-Tests $t
exit 0
