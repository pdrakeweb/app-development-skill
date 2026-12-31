# Pushes the trunk, and the release tag with it, for the coordinator. When a push fails, for whatever reason (the trunk moved, no
# network, a hook, a sign-in), the run's commits never stay on the local trunk: the next run would push them untested.
#   push -Base <BATCH_BASE> [-Tag vX.Y.Z]
# Exit 0: they're on the remote. 1: they aren't, and the trunk and the tag are as they were before the run. 2: they aren't, and they
# are still here, because it couldn't be undone safely. Prints one line either way. Never forces.
param([Parameter(Mandatory)] [string]$Base, [string]$Tag)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')
. (Join-Path $PSScriptRoot 'restore-trunk.ps1')
$Pipe = Get-Pipeline; $ErrorActionPreference = 'Continue'
function Invoke-Here { $o = @(git -C $Pipe.Root @args 2>&1 | ForEach-Object { "$_" }); $script:code = $LASTEXITCODE; $o }
$on = "$(Invoke-Here branch --show-current)"; if ($on -ne $Pipe.Trunk) { "NOT PUSHED: the main checkout is on '$on', not $($Pipe.Trunk). Nothing was changed."; exit 2 }
$from = "$(Invoke-Here rev-parse --verify --quiet "$Base^{commit}")"; if ($code) { "NOT PUSHED: $Base is no commit here. Nothing was changed."; exit 2 }

$refs = @("refs/heads/$($Pipe.Trunk)") + @(if ($Tag) { "refs/tags/$Tag" })
$said = Invoke-Here push --atomic $Pipe.Remote @refs
if (-not $code) { 'pushed'; exit 0 }
$why = "$(@($said -match '(?i)rejected|error|fatal|denied') + $said | Select-Object -First 1)".Trim()
# It may have arrived all the same.
$null = Invoke-Here fetch --quiet --no-tags $Pipe.Remote "+refs/heads/$($Pipe.Trunk):refs/remotes/$($Pipe.Main)"
if (-not $code) { $null = Invoke-Here merge-base --is-ancestor HEAD "refs/remotes/$($Pipe.Main)"; if (-not $code) { "pushed, though git said: $why"; exit 0 } }
# Someone may have committed here during the run. Going back would take theirs off as well.
$other = @(Invoke-Here log --first-parent --format=%s "$from..HEAD" | Where-Object { -not (Test-OwnCommit $_) })
if ($other.Count) { "NOT PUSHED ($why), and $($Pipe.Trunk) still has the commits: '$($other[0])' among them isn't the coordinator's."; exit 2 }
$undo = Invoke-Here reset --keep $from
if ($code) { "NOT PUSHED ($why), and $($Pipe.Trunk) still has the commits: $($undo -join ' ')"; exit 2 }
if ($Tag) { $null = Invoke-Here tag -d $Tag }
"NOT PUSHED ($why). $($Pipe.Trunk) is back at $($from.Substring(0, 7))$(if ($Tag) { " and $Tag is gone" })."
exit 1
