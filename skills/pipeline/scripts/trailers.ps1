# Lines a commit message must have when a branch changes certain files: a check that costs money or a person's time, which
# the coordinator can't run itself, so the worker says how it was done. trailers in .claude/pipeline.json:
#   @{ paths = pathspecs; trailer = 'Sim-check'; why; pass = pattern of answers that will do; owed = pattern of ones that will
#      do for now, with the full check still owed before a bigger release }
#   trailers -From <the trunk before this merge> -Ready <the queued commit>
# Prints one line per trailer the change needs: "ok ...", "owed ...", or "missing ...". Exit 1 when one is missing.
param([Parameter(Mandatory)] [string]$From, [Parameter(Mandatory)] [string]$Ready)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')
$Pipe = Get-Pipeline; $missing = $false
Set-Location (git rev-parse --show-toplevel).Trim()
foreach ($t in @($Pipe.Settings.trailers | Where-Object { $_ })) {
    if (-not @(git diff --name-only $From HEAD -- @($t.paths)).Count) { continue }
    if ($LASTEXITCODE -ne 0) { throw "git diff $From HEAD failed" }
    $said = @(git log "--format=%(trailers:key=$($t.trailer),valueonly)" "$From..$Ready" | Where-Object { $_ })[0]
    if (-not $said) { "missing: no '$($t.trailer):' line in the branch's commits ($($t.why))"; $missing = $true }
    elseif ($t.owed -and $said -match $t.owed) { "owed: $($t.trailer): $said" }
    elseif ($t.pass -and $said -notmatch $t.pass) { "missing: '$($t.trailer): $said' is not an answer this project takes ($($t.why))"; $missing = $true }
    else { "ok: $($t.trailer): $said" }
}
exit [int]$missing
