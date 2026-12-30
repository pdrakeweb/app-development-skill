# Decides whether a release is a point, minor or major one, from the change it carries. The level comes from the change,
# not from the worker, who always thinks theirs is small.
# Prints the level on the first line, then one line per reason.
#   level -Base <commit before the batch> [-Branches a,b] [-Head HEAD]
#
# The project lists what makes one (levels in .claude/pipeline.json), as rules: @{ match; lines; added; count; why }
#   match   a path pattern
#   lines   only when a changed line of those files matches this: '^[-+].*VERSION' for a format's version constant
#   added   true: only new files count
#   count   how many such files it takes (1)
# MAJOR   levels.major: people on the old and the new version can no longer work together, or something was removed.
# MINOR   levels.minor: a change that can lose data. Or a changed file whose rule calls for a feature suite or the super-suite
#         (suite.rules, the list the tests are chosen by): a point would skip them. Or, by size alone: new screens
#         (levels.screens, a pattern for new files), changed lines, changed files, or many point releases in a row (cadence:
#         the patch number counts them, because a minor resets it).
# POINT   everything else.
# The owner can set a branch's level (work level). One branch marked minor or major raises the whole release. "point" lowers
# a release only when every branch in it is marked point, and only a minor that is about size: never one from a rule, since
# those are the ones the long tests are for.
param(
    [Parameter(Mandatory)] [string]$Base,
    [string]$Head = 'HEAD',
    [string[]]$Branches = @(),
    [switch]$NoCadence,  # for trying the rules on past releases
    [string]$WorkDir     # where the owner's levels are kept (tests only)
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1'); . (Join-Path $PSScriptRoot 'suite-map.ps1')
$Pipe = Get-Pipeline; $L = $Pipe.Settings.levels
# With -File, "a,b" arrives as one string even for [string[]]: split it ourselves.
$Branches = @($Branches | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
Set-Location (git rev-parse --show-toplevel).Trim()
function Get-GitLines { param([string[]]$a) $out = & git @a; if ($LASTEXITCODE -ne 0) { throw "git $($a -join ' ') failed" }; @($out | Where-Object { $_ }) }

$files = @(Get-GitLines @('diff', '--name-only', $Base, $Head))
$added = @(Get-GitLines @('diff', '--name-only', '--diff-filter=A', $Base, $Head))
$lines = 0
foreach ($m in [regex]::Matches((& git diff --shortstat $Base $Head | Out-String), '(\d+) (insertion|deletion)')) { $lines += [int]$m.Groups[1].Value }

# The rules that fit, as reasons. ($r['count'], because $r.count is how many keys the table has.)
function Get-Hits($rules) {
    foreach ($r in @($rules | Where-Object { $_ })) {
        $hit = @($(if ($r.added) { $added } else { $files }) | Where-Object { $_ -match $r.match })
        if ($hit.Count -and $r.lines) {
            $hit = @($hit | Where-Object { @(Get-GitLines @('diff', '-U0', $Base, $Head, '--', $_) | Where-Object { $_ -notmatch '^(\+\+\+|---) ' -and $_ -match $r.lines }).Count })
        }
        if ($hit.Count -ge [Math]::Max(1, [int]$r['count'])) { "$(if ($r.why) { $r.why } else { "a change matching $($r.match)" }) ($($hit[0])$(if ($hit.Count -gt 1) { " and $($hit.Count - 1) more" }))" }
    }
}
$major = @(Get-Hits $L.major)
$minor = @(Get-Hits $L.minor) + @(Get-Reach $Pipe $Base $Head | Where-Object { $_.Suites.Count } | Group-Object { "$(if ($_.Suites -contains 'super') { 'the super-suite' } else { "the suites $($_.Suites -join ', ')" })|$($_.Why)" } | ForEach-Object {
    $what, $because = $_.Name -split '\|', 2; "it calls for $what$(if ($because) { ", $because" }) ($(Format-Files $_.Group))" })
$soft = @(
    if ($L.screens) { $s = @($added | Where-Object { $_ -match $L.screens }).Count; if ($s -ge [int]$L.screensFrom) { "$s new screens" } }
    if ([int]$L.lines -and $lines -ge [int]$L.lines) { "$lines changed lines" }
    if ([int]$L.files -and $files.Count -ge [int]$L.files) { "$($files.Count) changed files" }
    if (-not $NoCadence -and [int]$L.cadence) {
        $patch = [int]("$(Get-VersionAt $Pipe $Base)" -split '\.')[-1]
        if ($patch -ge [int]$L.cadence) { "$patch point releases since the last minor" }
    }
)

# What the owner said, from the work entries of the branches in this batch.
$owner = @(); $dir = if ($WorkDir) { $WorkDir } else { $Pipe.Work }
if ($Branches.Count -and (Test-Path $dir)) {
    foreach ($f in Get-ChildItem $dir -Filter *.json) { $e = Read-Json $f.FullName; if ($e.level -and $Branches -contains $e.branch) { $owner += $e.level } }
}
$allPoint = $Branches.Count -gt 0 -and @($owner | Where-Object { $_ -eq 'point' }).Count -ge $Branches.Count
$level = 'point'
$why = if ($major.Count) { $level = 'major'; $major | ForEach-Object { "major: $_" } }
       elseif ($owner -contains 'major') { $level = 'major'; 'major: the owner marked it' }
       elseif ($owner -contains 'minor') { $level = 'minor'; 'minor: the owner marked it' }
       elseif ($minor.Count) { $level = 'minor'; @($minor) + @($soft) | ForEach-Object { "minor: $_" } }
       elseif ($soft.Count -and $allPoint) { "point: the owner marked every branch point (it would otherwise be a minor: $($soft -join '; '))" }
       elseif ($soft.Count) { $level = 'minor'; $soft | ForEach-Object { "minor: $_" } }
       else { "point: $($files.Count) files, $lines lines, nothing this project's rules call bigger" }
$level
$why
