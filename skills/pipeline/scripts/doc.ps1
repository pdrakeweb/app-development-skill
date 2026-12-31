<#
  Read big markdown docs by section instead of whole. Cheap by design: output is capped.
    doc docs/SPEC.md                         # outline: line number + heading, indented by level
    doc docs/SPEC.md -Section 'Sign in'      # first heading containing the text, down to the next heading of same or higher level
    doc docs/SPEC.md -Find 'export|import'   # matching lines, each with its heading and line number (max 40)
    doc docs -Find 'timeout'                 # a directory searches every .md in it
  For a few lines around a hit, Read the file with offset/limit using the line numbers printed here.
#>
param(
  [Parameter(Mandatory)][string]$Path,
  [string]$Section = '',
  [string]$Find = '',
  [int]$Max = 40,
  [int]$MaxSectionLines = 150
)
$files = if (Test-Path $Path -PathType Container) { Get-ChildItem $Path -Recurse -Filter *.md } else { Get-Item $Path }
foreach ($f in $files) {
  $lines = Get-Content $f.FullName
  $heads = @(); $fence = $false
  for ($i = 0; $i -lt $lines.Count; $i++) {
    if ($lines[$i] -match '^```') { $fence = -not $fence }
    if (-not $fence -and $lines[$i] -match '^(#{1,6})\s+(.*)') { $heads += [pscustomobject]@{ N = $i + 1; L = $Matches[1].Length; T = $Matches[2] } }
  }
  $rel = Resolve-Path -Relative $f.FullName
  if ($Section) {
    $h = $heads | Where-Object { $_.T -like "*$Section*" } | Select-Object -First 1
    if (-not $h) { if ($files.Count -eq 1) { "No heading containing '$Section' in $rel" }; continue }
    $end = $lines.Count
    $next = $heads | Where-Object { $_.N -gt $h.N -and $_.L -le $h.L } | Select-Object -First 1
    if ($next) { $end = $next.N - 1 }
    $stop = [Math]::Min($end, $h.N + $MaxSectionLines - 1)
    "$rel`:$($h.N)-$stop"
    $lines[($h.N - 1)..($stop - 1)]
    if ($stop -lt $end) { "... section continues to line $end; Read with offset $($stop + 1)" }
  } elseif ($Find) {
    $n = 0
    for ($i = 0; $i -lt $lines.Count -and $n -lt $Max; $i++) {
      if ($lines[$i] -match $Find) {
        $h = $heads | Where-Object { $_.N -le $i + 1 } | Select-Object -Last 1
        $text = $lines[$i].Trim(); if ($text.Length -gt 160) { $text = $text.Substring(0, 160) + '...' }
        "$rel`:$($i + 1) [$($h.T)] $text"; $n++
      }
    }
  } else {
    "$rel ($($lines.Count) lines)"
    $heads | ForEach-Object { '{0,6} {1}{2}' -f $_.N, ('  ' * ($_.L - 1)), $_.T }
  }
}
