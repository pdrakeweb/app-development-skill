# The reverts of a branch's earlier merges that still hold, newest first, one hash a line. Undo each in that order before the
# branch is merged again: git calls the old commits merged, so without this only the newest ones would come back.
#   reverts <branch>
# A second failure also reverts what brought the first attempt back: Revert "Reapply "Integrate ...". Those count too, or the
# third attempt loses the first. Git before 2.43 says Revert "Revert "... for Reapply.
param([Parameter(Mandatory)] [string]$Branch)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')
$Pipe = Get-Pipeline
$log = @(git -C $Pipe.Root log --topo-order '--format=%H %s' $Pipe.Trunk); if ($LASTEXITCODE -ne 0) { throw 'git log failed' }
$rx = '^(?<sha>\w+) Revert "(Reapply "|Revert "Revert ")*Integrate ' + [regex]::Escape($Branch) + ' \(ready '
foreach ($l in $log) {
    if ($l -cnotmatch $rx) { continue }
    $sha = $Matches.sha
    if (-not (git -C $Pipe.Root log -1 --format=%H --fixed-strings "--grep=This reverts commit $sha" $Pipe.Trunk)) { $sha }
}
exit 0
