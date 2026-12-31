# Checks scripts/release-plan.ps1. Run after changing it: pwsh -NoProfile -File tools/test-release-plan.ps1
. (Join-Path $PSScriptRoot '../skills/app-development/scripts/release-plan.ps1')
$steps = 'jvm-tests', 'builds', 'install', 'smoke', 'release-build'
$script:bad = 0
function Check([string]$name, $got, $want) {
    if ("$got" -eq "$want") { Write-Host "ok    $name" } else { $script:bad++; Write-Host "FAIL  $name`: got '$got', want '$want'" }
}
function Q($b, $u = 'normal', $waited = 0, $release = $true, $solo = $false) { @{ Branch = $b; Urgency = $u; Waited = $waited; Release = $release; Solo = $solo } }
function W($b, $remaining, $u = 'normal') { @{ Branch = $b; Urgency = $u; Remaining = $remaining } }
function Show($d) { if ($d.Go.Count) { "go $($d.Go -join ',')" } elseif ($d.WaitFor.Count) { "wait $($d.WaitFor -join ',')" } else { 'idle' } }
function D($q, $in, $now = $false) { Show (Get-ReleaseDecision $q $in 10 $now) }

Check 'nothing queued' (D @() @((W x 5))) 'idle'
Check 'nobody else working: go' (D @((Q a)) @()) 'go a'
Check 'all queued branches share a release' (D @((Q a), (Q b)) @()) 'go a,b'
Check 'one queued, one due in 5: wait' (D @((Q a)) @((W x 5))) 'wait x'
Check 'one queued, one due in 15: wait' (D @((Q a)) @((W x 15))) 'wait x'
Check 'one queued, one due in 25: go' (D @((Q a)) @((W x 25))) 'go a'
Check 'three queued, one due in 8: go, too many held up' (D @((Q a), (Q b), (Q c)) @((W x 8))) 'go a,b,c'
Check 'two arriving close together: wait for both' (D @((Q a)) @((W x 3), (W y 4))) 'wait x,y'
Check 'near and far: wait for the near one only' (D @((Q a)) @((W x 3), (W y 60))) 'wait x'
Check 'can-wait is held for work 30 minutes off' (D @((Q a 'can-wait')) @((W x 30))) 'wait x'
Check 'asap goes at once, alone' (D @((Q a), (Q b 'asap')) @((W x 2))) 'go b'
Check 'release now takes everything' (D @((Q a), (Q b)) @((W x 2)) $true) 'go a,b'
Check 'held to the cap: go' (D @((Q a 'normal' 38)) @((W x 5))) 'go a'
Check 'can-wait cap also ends' (D @((Q a 'can-wait' 118)) @((W x 5))) 'go a'
Check 'held 8 minutes is inside the cap: wait' (D @((Q a 'normal' 8)) @((W x 5))) 'wait x'
Check 'held 11 minutes, work due in 5: the cap ends the chain' (D @((Q a 'normal' 11)) @((W x 5))) 'go a'
Check 'can-wait held an hour is inside its cap: wait' (D @((Q a 'can-wait' 58)) @((W x 5))) 'wait x'
# At normal the cap limits one hold (1.5 cycles); for can-wait the arithmetic does (under 8 cycles).
Check 'one hold: 14 minutes at normal' (D @((Q a)) @((W x 14))) 'wait x'
Check 'one hold: not 16 at normal' (D @((Q a)) @((W x 16))) 'go a'
Check 'one hold: never 2 cycles at normal' (D @((Q a)) @((W x 20), (W y 20), (W z 20))) 'go a'
Check 'one hold: 79 minutes at can-wait' (D @((Q a 'can-wait')) @((W x 79))) 'wait x'
Check 'one hold: never 8 cycles at can-wait' (D @((Q a 'can-wait')) @((W x 80), (W y 80), (W z 80))) 'go a'
Check 'two queued: 9 minutes' (D @((Q a), (Q b)) @((W x 9))) 'wait x'
Check 'two queued: not 10' (D @((Q a), (Q b)) @((W x 10))) 'go a,b'
Check 'three queued: 7 minutes' (D @((Q a), (Q b), (Q c)) @((W x 7))) 'wait x'
Check 'save factor 1: 9 minutes' (Show (Get-ReleaseDecision @((Q a)) @((W x 9)) 10 $false 1)) 'wait x'
Check 'save factor 1: not 10' (Show (Get-ReleaseDecision @((Q a)) @((W x 10)) 10 $false 1)) 'go a'
Check 'docs go now while the release waits' (D @((Q a), (Q d 'normal' 0 $false)) @((W x 5))) 'go d'
Check 'docs join a release that is going anyway' (D @((Q a), (Q d 'normal' 0 $false)) @()) 'go a,d'
Check 'docs alone never wait' (D @((Q d 'normal' 0 $false)) @((W x 2))) 'go d'
Check 'failed batch: one at a time' (D @((Q a 'normal' 0 $true $true), (Q b 'normal' 0 $true $true), (Q c)) @()) 'go a'
Check 'failed batch: the asap one first' (D @((Q a 'normal' 0 $true $true), (Q b 'asap' 0 $true $true)) @()) 'go b'
Check 'even an asap arrival due in 12 does not hold two branches' (D @((Q a), (Q b)) @((W x 12 'asap'))) 'go a,b'
Check 'an asap arrival due in 8 holds three branches' (D @((Q a), (Q b), (Q c)) @((W x 8 'asap'))) 'wait x'

# A failed batch comes back in halves: Solo is the largest group.
Check 'retry: half of a failed batch of four' (D @((Q a 'normal' 0 $true 2), (Q b 'normal' 0 $true 2), (Q c 'normal' 0 $true 2), (Q d 'normal' 0 $true 2)) @()) 'go a,b'
Check 'retry: then each alone' (D @((Q a 'normal' 0 $true 1), (Q b 'normal' 0 $true 1), (Q c)) @()) 'go a'
Check 'retry: a half goes ahead of the release in line' (Get-ReleaseDecision @((Q a 'normal' 0 $true 2), (Q b 'normal' 0 $true 2)) @() 10).Jump $true
Check 'retry: fewer left than the half' (D @((Q a 'normal' 0 $true 3)) @()) 'go a'
Check 'retry: the urgent one is in the first half' (D @((Q a 'normal' 0 $true 2), (Q b 'normal' 0 $true 2), (Q c 'asap' 0 $true 2)) @()) 'go c,a'
# The settle time is off unless asked for: the checks above run without it.
function S($q, $in = @(), $now = $false) { Show (Get-ReleaseDecision $q $in 10 $now 2 6) }
Check 'settle: a new branch waits' (S @((Q a 'normal' 1))) 'wait a'
Check 'settle: then goes' (S @((Q a 'normal' 6))) 'go a'
Check 'settle: the wait is what is left' (Get-ReleaseDecision @((Q a 'normal' 4)) @() 10 $false 2 6).WaitMinutes 2
Check 'settle: counted from the newest branch' (S @((Q a 'normal' 9), (Q b 'normal' 2))) 'wait a,b'
Check 'settle: twice as long if all can wait' (S @((Q a 'can-wait' 8))) 'wait a'
Check 'settle: can-wait then goes' (S @((Q a 'can-wait' 12))) 'go a'
Check 'settle: a normal branch sets the pace' (S @((Q a 'can-wait' 8), (Q b 'normal' 7))) 'go a,b'
Check 'settle: work too far off does not end it' (S @((Q a 'normal' 1)) @((W x 60))) 'wait a'
Check 'settle: a hold for registered work comes first' (S @((Q a 'normal' 1)) @((W x 5))) 'wait x'
Check 'settle: asap never waits' (S @((Q a 'asap'))) 'go a'
Check 'settle: release now never waits' (S @((Q a)) @() $true) 'go a'
Check 'settle: a solo retry never waits' (S @((Q a 'normal' 0 $true $true))) 'go a'
Check 'settle: docs alone never wait' (S @((Q d 'normal' 0 $false))) 'go d'
Check 'settle: docs go while the release settles' (S @((Q a 'normal' 1), (Q d 'normal' 1 $false))) 'go d'
Check 'settle: never past the cap' (S @((Q a 'normal' 38), (Q b 'normal' 0))) 'go a,b'
Check 'settle: the forecast counts it' ((@(Get-ReleaseForecast @((Q a)) @() 10 $false $null 0 2 6) | ForEach-Object { "$($_.Branches -join '+')@$($_.Ready)" }) -join ' ') 'a@16'

# After a missed hold, no second one for registered work on that queue.
function N($q, $in, $settle = 0) { Get-ReleaseDecision $q $in 10 $false 2 $settle $true }
Check 'no hold: after a missed hold it goes' (Show (N @((Q a)) @((W x 5)))) 'go a'
Check 'no hold: says why' (N @((Q a)) @((W x 5))).Why 'an earlier hold missed its work, so there is no second one'
Check 'no hold: nothing registered keeps its reason' (N @((Q a)) @()).Why 'no other work is registered'
Check 'no hold: the settle time still applies' (Show (N @((Q a 'normal' 1)) @((W x 5)) 6)) 'wait a'
Check 'no hold: asap still goes alone' (Show (N @((Q a), (Q b 'asap')) @((W x 5)))) 'go b'
function FN($q, $in) { (@(Get-ReleaseForecast $q $in 10 $false $null 0 2 6 $true) | ForEach-Object { "$($_.Branches -join '+')@$($_.Ready)" }) -join ' ' }
Check 'no hold: forecast goes without the work' (FN @((Q a 'normal' 6)) @((W x 5))) 'a@10 x@21'
Check 'no hold: a docs run does not clear it' (FN @((Q a 'normal' 1), (Q d 'normal' 1 $false)) @((W x 9))) 'a@15 x@25'

# Release locks: a branch the owner put in a particular release on the board.
function P($q, $in, $pins, $now = $false, $noHold = $false) { Show (Get-ReleaseDecision $q $in 10 $now 2 0 $noHold $pins) }
function FP($q, $in, $pins, $run = $null) { (@(Get-ReleaseForecast $q $in 10 $false $run 0 2 0 $false $pins) | ForEach-Object { "$($_.Slot):$(@($_.Branches | Sort-Object) -join '+')@$([Math]::Round($_.Ready))" }) -join ' ' }
function M($h) { (@($h.Keys | Sort-Object) | ForEach-Object { "$_=$($h[$_])" }) -join ' ' }
Check 'lock: no locks changes nothing' (P @((Q a)) @((W x 25)) @{}) 'go a'
Check 'lock: held for work far off' (P @((Q a)) @((W x 90)) @{ x = 0 }) 'wait x'
Check 'lock: held past the cap' (P @((Q a 'normal' 300)) @((W x 90)) @{ x = 0 }) 'wait x'
Check 'lock: held even after a missed hold' (P @((Q a)) @((W x 90)) @{ x = 0 } $false $true) 'wait x'
Check 'lock: waits for all of them' (P @((Q a)) @((W x 5), (W y 90)) @{ x = 0; y = 0 }) 'wait x,y'
Check 'lock: goes once it is queued' (P @((Q a), (Q x)) @() @{ x = 0 }) 'go a,x'
Check 'lock: says it is held for a lock' (Get-ReleaseDecision @((Q a)) @((W x 90)) 10 $false 2 0 $false @{ x = 0 }).Pinned $true
Check 'lock: an ordinary hold is not one' ([string](Get-ReleaseDecision @((Q a)) @((W x 5)) 10 $false 2 0 $false @{}).Pinned) ''
Check 'lock: a branch in a later release stays out' (P @((Q a), (Q b)) @() @{ b = 1 }) 'go a'
Check 'lock: work in a later release holds nothing' (P @((Q a)) @((W x 5)) @{ x = 1 }) 'go a'
Check 'lock: all queued is for later, so the next one comes first' (P @((Q b)) @((W x 25)) @{ b = 1 }) 'wait x'
Check 'lock: asap goes ahead of a held release' (P @((Q a), (Q u 'asap')) @((W x 90)) @{ x = 0 }) 'go u'
Check 'lock: asap put in a later release waits its turn' (P @((Q a), (Q u 'asap')) @() @{ u = 1 }) 'go a'
Check 'lock: a retry goes ahead of a held release' (P @((Q a), (Q r 'normal' 0 $true $true)) @((W x 90)) @{ x = 0 }) 'go r'
Check 'lock: a retry says it went ahead' (Get-ReleaseDecision @((Q r 'normal' 0 $true $true)) @() 10).Jump $true
Check 'lock: docs go ahead of a held release' (P @((Q a), (Q d 'normal' 0 $false)) @((W x 90)) @{ x = 0 }) 'go d'
Check 'lock: release now does not wait' (P @((Q a)) @((W x 90)) @{ x = 0 } $true) 'go a'
Check 'lock: release now leaves later ones out' (P @((Q a), (Q b)) @() @{ b = 1 } $true) 'go a'
Check 'lock: the settle time still applies once it is queued' (Show (Get-ReleaseDecision @((Q a 'normal' 9), (Q x 'normal' 1)) @() 10 $false 2 6 $false @{ x = 0 })) 'wait a,x'
Check 'resolve: gone work loses its lock' (M (Resolve-Pins @{ x = 0; z = 1 } @((Q a)) @((W x 5)))) 'x=0'
Check 'resolve: an empty next release moves the rest up' (M (Resolve-Pins @{ b = 1; c = 3 } @((Q b)) @((W c 5)))) 'b=0 c=2'
Check 'resolve: unlocked work keeps its place first' (M (Resolve-Pins @{ b = 1 } @((Q b)) @((W x 5)))) 'b=1'
Check 'resolve: no locks' (M (Resolve-Pins $null @((Q a)) @())) ''
Check 'step: later ones move up' (M (Step-Pins @{ a = 0; b = 1; c = 2 } @('a', 'q'))) 'b=0 c=1'
Check 'step: asap moves nothing' (M (Step-Pins @{ b = 1 } @('u') $true)) 'b=1'
Check 'step: release now, with one still missing, moves nothing' (M (Step-Pins @{ x = 0; b = 1 } @('a'))) 'b=1 x=0'
Check 'forecast: the release is held for the lock' (FP @((Q a)) @((W x 40)) @{ x = 0 }) '0:a+x@50'
Check 'forecast: says what it is held for' ((@(Get-ReleaseForecast @((Q a)) @((W x 40)) 10 $false $null 0 2 0 $false @{ x = 0 })[0].Held) -join ',') 'x'
Check 'forecast: a queued branch moved to the second release' (FP @((Q a), (Q b)) @() @{ b = 1 }) '0:a@10 1:b@20'
Check 'forecast: work due now, put in the second release' (FP @((Q a)) @((W x 2)) @{ x = 1 }) '0:a@10 1:x@20'
Check 'forecast: a third release' (FP @((Q a), (Q b), (Q c)) @() @{ b = 1; c = 2 }) '0:a@10 1:b@20 2:c@30'
Check 'forecast: places count from after the run' (FP @((Q b)) @() @{ b = 0 } @{ Branches = @('t'); Release = $true; Elapsed = 4 }) ':t@6 0:b@16'
Check 'forecast: asap has no place, and moves none' (FP @((Q u 'asap'), (Q a)) @((W x 40)) @{ x = 0 }) ':u@10 0:a+x@50'
Check 'forecast: locks given are left as they were' (& { $h = @{ b = 1 }; $null = FP @((Q a), (Q b)) @() $h; M $h }) 'b=1'

Check 'why: held long enough' (Get-ReleaseDecision @((Q a 'normal' 38)) @((W x 5)) 10).Why 'a queued branch has been held long enough'
Check 'why: too far off' (Get-ReleaseDecision @((Q a)) @((W x 78)) 10).Why 'the next work is too far off to be worth the delay'

Check 'remaining: on time' (Get-RemainingMinutes 20 5) 15
Check 'remaining: corrected estimate' (Get-RemainingMinutes 20 5 1.5) 25
Check 'remaining: late' (Get-RemainingMinutes 20 24) 6
Check 'remaining: given up on' ([string](Get-RemainingMinutes 20 40)) ''
Check 'correction needs three samples' (Get-EstimateCorrection @(2, 2)) 1
Check 'correction is the median' (Get-EstimateCorrection @(0.8, 1.5, 9)) 1.5
Check 'correction is bounded' (Get-EstimateCorrection @(0.1, 0.1, 0.1)) 0.5
function F($q, $in, $run = $null, $now = $false) { (@(Get-ReleaseForecast $q $in 10 $now $run) | ForEach-Object { "$($_.Branches -join '+')@$([Math]::Round($_.Ready))" }) -join ' ' }
Check 'forecast: nothing' (F @() @()) ''
Check 'forecast: goes now' (F @((Q a)) @()) 'a@10'
Check 'forecast: held, then shared' (F @((Q a)) @((W x 5))) 'a+x@15'
Check 'forecast: uses the save factor' ((@(Get-ReleaseForecast @((Q a)) @((W x 15)) 10 $false $null 0 1) | ForEach-Object { $_.Branches -join '+' }) -join ' ') 'a x'
Check 'forecast: far work gets the next one' (F @((Q a)) @((W x 30))) 'a@10 x@40'
Check 'forecast: work due during a run shares the one after' (F @() @((W x 3), (W y 6)) @{ Branches = @('r'); Release = $true; Elapsed = 2 }) 'r@8 x+y@18'
Check 'forecast: an overdue run is about to end' (F @((Q a)) @() @{ Branches = @('r'); Release = $true; Elapsed = 14 }) 'r@1 a@11'
Check 'forecast: asap alone, then the rest' (F @((Q a), (Q b 'asap')) @()) 'b@10 a@20'
Check 'forecast: when tests start' ((@(Get-ReleaseForecast @((Q a)) @((W x 5), (W y 40)) 10 $false @{ Branches = @('r'); Release = $true; Elapsed = 2 }) | ForEach-Object { [Math]::Round($_.Start) }) -join ' ') '-2 8 40'
Check 'forecast: a bigger batch takes longer' ((@(Get-ReleaseForecast @((Q a), (Q b), (Q c)) @() 10 $false $null 1.5) | ForEach-Object { $_.Ready }) -join ' ') '13'
Check 'forecast: the run''s own length counts' ((@(Get-ReleaseForecast @((Q a)) @() 10 $false @{ Branches = @('r'); Release = $true; Elapsed = 9; RunMinutes = 14 }) | ForEach-Object { $_.Ready }) -join ' ') '5 15'
$past = @(10, 10, 10, 12 | ForEach-Object { @{ Minutes = $_; Changes = 1; Steps = @{ 'jvm-tests' = 2; 'builds' = 5; 'install' = 6; 'smoke' = 6.5; 'release-build' = $_ - 0.5 } } })
$m = Get-RunModel ($past + @{ Minutes = 16; Changes = 4; Steps = @{} })
Check 'model: each further branch' $m.Extra 2
Check 'model: one branch' $m.One 10
Check 'model: no history' (Get-RunModel @()).One 10
Check 'length: nothing done yet' (Get-RunLength $past @{} 1 10 $steps) 10
Check 'length: slow tests move the end' (Get-RunLength $past @{ 'jvm-tests' = 4 } 4.5 10 $steps) 12
Check 'length: a stuck emulator keeps moving it' (Get-RunLength $past @{ 'jvm-tests' = 2; 'builds' = 5 } 11 10 $steps) 15
Check 'length: nearly out' (Get-RunLength $past @{ 'jvm-tests' = 2; 'builds' = 5; 'install' = 6; 'smoke' = 6.5; 'release-build' = 9 } 9.1 10 $steps) 9.5
Check 'length: no history' (Get-RunLength @() @{ 'jvm-tests' = 2 } 3 10 $steps) 10
Check 'forecast: docs cut no release' (F @((Q d 'normal' 0 $false)) @()) ''
Check 'forecast: leaves its input alone' $(($qq = Q a), (Get-ReleaseForecast @($qq) @((W x 5)) 10) | Out-Null; $qq.Waited) 0
# A batch must not count as a slow single run, and each prediction uses earlier runs only.
$hist = @(10, 10, 10, 10 | ForEach-Object { @{ Minutes = $_; Changes = 1; Steps = @{ 'jvm-tests' = 2; 'builds' = 5 } } }) + @{ Minutes = 14.8; Changes = 5; Steps = @{ 'jvm-tests' = 2; 'builds' = 9.8 } }
$b = Get-RunBacktest $hist $steps
Check 'backtest: runs predicted' $b.Runs 2
Check 'backtest: a plain median misses the batch' $b.Median 2.4
Check 'backtest: the model does not' $b.Model 0
Check 'backtest: after a step' $b.After['builds'] 0
Check 'backtest: no history' (Get-RunBacktest @() $steps).Runs 0
if ($script:bad) { Write-Host "$($script:bad) FAILED"; exit 1 } else { Write-Host 'ALL PASSED' }
