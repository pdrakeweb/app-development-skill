# Keeps a release's files: copies what the checks built (release.artifacts in .claude/pipeline.json) into
# .pipeline/releases/v<version>/. They are never built again: a second build would not be the one that was tested.
#   artifacts <version>
# An artifact: @{ from = path or pattern; as = 'app-{version}.zip'; upload = $true for the ones that go to Google Drive }
param([Parameter(Mandatory)] [string]$Version)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')
$Pipe = Get-Pipeline; $Version = $Version.TrimStart('v')
if ($Version -notmatch '^\d+\.\d+\.\d+$') { throw "Not a release version: $Version" }
$list = @($Pipe.Settings.release.artifacts | Where-Object { $_ })
if (-not $list.Count) { 'no files to keep (release.artifacts is empty)'; exit 0 }
$to = Join-Path $Pipe.Releases "v$Version"; New-Item -ItemType Directory -Force $to | Out-Null
foreach ($a in $list) {
    $found = @(Get-ChildItem (Join-Path $Pipe.Root $a.from) -File -ErrorAction SilentlyContinue)
    if ($found.Count -ne 1) { throw "Expected one file at $($a.from), found $($found.Count)." }
    $name = if ($a.as) { $a.as.Replace('{version}', $Version) } else { $found[0].Name }
    if ($name -notmatch [regex]::Escape($Version)) { throw "release.artifacts: '$($a.as)' needs {version} in its name, so releases can be told apart." }
    Copy-Item $found[0].FullName (Join-Path $to $name) -Force; Join-Path $to $name
}
