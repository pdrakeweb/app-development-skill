# The arithmetic behind a release queue (references/parallel-development.md section 7): what a run will take, whether to
# hold the queue for work that is nearly done, and which release each branch will be in. Functions only, no side effects.
# Needs PowerShell 7. The shipped watcher (skills/pipeline) dot-sources it; so can one of your own. All times are minutes of wall clock.

function Get-Percentile([double[]]$Values, [double]$P) {
    $v = @($Values | Sort-Object); if (-not $v.Count) { return $null }
    $i = ($v.Count - 1) * $P; $a = [int][Math]::Floor($i); $b = [Math]::Min($a + 1, $v.Count - 1)
    $v[$a] + ($v[$b] - $v[$a]) * ($i - $a)
}
function Get-Median([double[]]$Values) { Get-Percentile $Values 0.5 }

# ---- how long a run takes ----
# $Past is finished releases, oldest first: @{ Minutes; Changes = how many branches; Steps = @{ step = minute it ended } }.
# Leave out failed runs, runs that cut no release, and runs something unusual disturbed.

# @{ One = minutes with one branch; Extra = minutes for each further branch }.
# One is the 60th percentile, not the median, because runs go over by more than they come in under.
function Get-RunModel($Past) {
    $p = @($Past | Where-Object { $_ }); if (-not $p.Count) { return @{ One = 10.0; Extra = 1.2 } }
    $single = Get-Median ([double[]]@($p | Where-Object { $_.Changes -eq 1 } | Select-Object -Last 7 | ForEach-Object { $_.Minutes }))
    $extra = if ($null -ne $single) { Get-Median ([double[]]@($p | Where-Object { $_.Changes -gt 1 } | Select-Object -Last 7 | ForEach-Object { ($_.Minutes - $single) / ($_.Changes - 1) })) }
    $extra = if ($null -eq $extra) { 1.2 } else { [Math]::Min(3.0, [Math]::Max(0.3, $extra)) }
    $ones = [double[]]@($p | Select-Object -Last 10 | ForEach-Object { $_.Minutes - $extra * ($_.Changes - 1) })
    @{ One = [Math]::Max(1.0, (Get-Percentile $ones 0.6)); Extra = $extra }
}

# The full length to expect of the run under way. Each finished step says more than the plan did: from there, take what
# was left in past runs. While a step is overdue, the end moves with it.
# $Done: step -> minute it ended. $Planned: One + Extra * (branches - 1). $StepNames: the steps every release has, in order.
function Get-RunLength($Past, $Done, [double]$Elapsed, [double]$Planned, [string[]]$StepNames) {
    $left = {
        param($step)
        $v = @($Past | Where-Object { $_ -and $_.Steps -and $_.Steps[$step] } | Select-Object -Last 7 | ForEach-Object { $_.Minutes - $_.Steps[$step] })
        if ($v.Count -ge 3) { Get-Median ([double[]]$v) }
    }
    $length = $Planned; $at = -1
    for ($i = 0; $i -lt $StepNames.Count; $i++) {
        $ended = if ($Done) { $Done[$StepNames[$i]] }
        if ($ended) { $at = $i; $l = & $left $StepNames[$i]; if ($null -ne $l) { $length = $ended + $l } }
    }
    $next = if ($at + 1 -lt $StepNames.Count) { & $left $StepNames[$at + 1] }
    [Math]::Max($length, $Elapsed + $(if ($null -ne $next) { $next } else { 0.25 }))
}

# Is the model better than a plain median on your own history? Predicts each run from the runs before it only.
# Returns the average miss in minutes: @{ Runs; Median; Model; After = step -> miss once that step has ended }.
# Try a new formula here first, and keep it only if it wins.
function Get-RunBacktest($Past, [string[]]$StepNames, [int]$Skip = 3) {
    $p = @($Past | Where-Object { $_ }); $median = @(); $model = @(); $after = [ordered]@{}
    for ($i = [Math]::Max(1, $Skip); $i -lt $p.Count; $i++) {
        $before = @($p[0..($i - 1)]); $run = $p[$i]; $done = @{}
        $m = Get-RunModel $before; $planned = $m.One + $m.Extra * ($run.Changes - 1)
        $median += [Math]::Abs($run.Minutes - (Get-Median ([double[]]@($before | Select-Object -Last 7 | ForEach-Object { $_.Minutes }))))
        $model += [Math]::Abs($run.Minutes - $planned)
        foreach ($s in $StepNames) {
            if (-not ($run.Steps -and $run.Steps[$s])) { continue }
            $done[$s] = $run.Steps[$s]
            $after[$s] = @($after[$s] | Where-Object { $null -ne $_ }) + [Math]::Abs($run.Minutes - (Get-RunLength $before $done $run.Steps[$s] $planned $StepNames))
        }
    }
    $avg = { param($x) if (@($x).Count) { [Math]::Round((@($x) | Measure-Object -Average).Average, 2) } }
    foreach ($s in @($after.Keys)) { $after[$s] = & $avg $after[$s] }
    @{ Runs = $model.Count; Median = (& $avg $median); Model = (& $avg $model); After = $after }
}

# ---- when a worker will be done ----

# How far off workers' estimates have been: the median of actual/estimated over the last 10, kept within 0.5 to 3.
# 1 until there are three samples.
function Get-EstimateCorrection([double[]]$Ratios) {
    $r = @($Ratios | Select-Object -Last 10)
    if ($r.Count -lt 3) { return 1.0 }
    [Math]::Min(3.0, [Math]::Max(0.5, (Get-Median $r)))
}

# Minutes until a registered worker is expected to queue, or $null when it isn't worth counting on. Once it's late, the
# best guess is a quarter of the time it has already taken; at twice its estimate, stop expecting it.
function Get-RemainingMinutes([double]$Estimate, [double]$Elapsed, [double]$Correction = 1.0) {
    $expected = [Math]::Max(1.0, $Estimate * $Correction)
    if ($Elapsed -lt $expected) { return [Math]::Max(1.0, $expected - $Elapsed) }
    if ($Elapsed -ge 2 * $expected) { return $null }
    [Math]::Max(2.0, 0.25 * $Elapsed)
}

# ---- release locks ----

# The owner locks a branch into a particular release on the board (section 10). $Pins maps a branch to that release's place
# in line: 0 is the next one to start, 1 the one after. Places, not versions, so a version number that changes moves
# nothing. The release waits until every branch locked into it is queued; a branch locked into a later one stays out.
function Get-Pin($Pins, [string]$Branch) { if ($Pins -and $Pins.ContainsKey($Branch)) { [int]$Pins[$Branch] } else { 0 } }

# The locks as they stand now: gone when the branch is neither queued nor registered, and moved up while nothing at all
# would go in the next release. Call it on every poll, and save the result.
function Resolve-Pins($Pins, $Queue, $Incoming) {
    $all = @(@($Queue) + @($Incoming) | Where-Object { $_ } | ForEach-Object { $_.Branch })
    $p = @{}; if ($Pins) { foreach ($k in @($Pins.Keys)) { if ($all -contains $k) { $p[$k] = [Math]::Max(0, [int]$Pins[$k]) } } }
    if ($p.Count -and -not @($all | Where-Object { (Get-Pin $p $_) -eq 0 }).Count) {
        $min = ($p.Values | Measure-Object -Minimum).Minimum; foreach ($k in @($p.Keys)) { $p[$k] -= $min }
    }
    $p
}

# The locks once a release with $Go has started: each later one moves up a place, unless the release went ahead of the one
# in line ($Jump, from the decision: as soon as possible, or a retry) or left out a branch locked into it ("release now").
# Not for a run that cuts no release: there, only drop the locks of the branches that went.
function Step-Pins($Pins, $Go, [bool]$Jump = $false) {
    $p = @{}; if ($Pins) { foreach ($k in @($Pins.Keys)) { if (@($Go) -notcontains $k) { $p[$k] = [int]$Pins[$k] } } }
    if (-not $Jump -and -not @($p.Values | Where-Object { $_ -eq 0 }).Count) { foreach ($k in @($p.Keys)) { $p[$k]-- } }
    $p
}

# ---- go or hold ----

# $Queue:    @{ Branch; Urgency (asap|normal|can-wait); Release ($false: docs or tooling); Waited; Solo (0, or how many a retry may hold) }, oldest first
# $Incoming: @{ Branch; Urgency; Remaining }. Include locked work however late or idle it is, with a guess for Remaining: a
#            branch that is in neither list loses its lock.
# $Cycle:    minutes for a release with one branch (Get-RunModel's One)
# $SaveFactor: how many cycles' worth of minutes a saved release counts for. 1 counts only the time; 2 also allows for the
#            coordinator session's tokens. With the caps below, it sets how long one hold can be.
# $Settle:   with no registered work worth holding for, still wait until the newest queued branch has been queued this
#            many minutes (twice as many if every branch can wait), in case a follow-up comes. 0 is off. Replay your own
#            arrivals before setting it: every release pays for it.
# $NoHold:   an earlier hold for registered work ran out before its work queued, so don't start another for this
#            queue. The watcher keeps that state and clears it when a release starts (section 7).
# $Pins:     the release locks, from Resolve-Pins. A hold for one has no cap and no deadline, and ignores $NoHold.
# Returns @{ Go = the branches to integrate now (may be empty); WaitFor = branches held for, or the queued branches
#            themselves while they settle; WaitMinutes; Why; Pinned = $true when held for a lock; Jump = $true when it goes
#            ahead of the release in line }
#
# Going now finishes what's queued after one cycle, and whatever arrives meanwhile waits for that cycle to end and then
# needs a second one. Waiting r minutes delays each queued branch by r, spares the arrivals that wait, and saves one
# whole cycle, counted $SaveFactor times. Wait only when the saving is larger.
function Get-ReleaseDecision($Queue, $Incoming, [double]$Cycle, [bool]$ReleaseNow = $false, [double]$SaveFactor = 2.0, [double]$Settle = 0, [bool]$NoHold = $false, $Pins = $null) {
    $q = @($Queue | Where-Object { $_ }); $in = @($Incoming | Where-Object { $_ }); $anyQueued = [bool]$q.Count
    if ($Pins -and $Pins.Count) {
        $q = @($q | Where-Object { (Get-Pin $Pins $_.Branch) -eq 0 }); $in = @($in | Where-Object { (Get-Pin $Pins $_.Branch) -eq 0 })
    }
    $need = @($in | Where-Object { $Pins -and $Pins.ContainsKey($_.Branch) } | Sort-Object { $_.Remaining })   # locked into this release, not queued yet
    $first = if ($need.Count) { $need[-1] } else { @($in | Sort-Object { $_.Remaining })[0] }
    $registered = [bool]$in.Count; if ($NoHold) { $in = @() }
    $go = { param($items, $why) @{ Go = @($items | ForEach-Object { $_.Branch }); WaitFor = @(); WaitMinutes = 0; Why = $why } }
    if (-not $q.Count -and $anyQueued -and $first) {   # all that's queued is locked into later releases, so the next one comes first
        return @{ Go = @(); WaitFor = @($first.Branch); WaitMinutes = [Math]::Max(0.5, [double]$first.Remaining); Pinned = $true
                  Why = "what's queued is in a later release, and $($first.Branch) goes first" }
    }
    if (-not $q.Count) { return (& $go @() 'nothing queued') }

    $asap = @($q | Where-Object { $_.Urgency -eq 'asap' -and -not $_.Solo })
    if ($asap.Count) { $d = & $go $asap 'marked as soon as possible, so nothing else goes with it'; $d.Jump = $true; return $d }
    # A batch that failed is retried in halves, to find the one at fault without a release for every branch. Solo is the
    # largest group a branch may be retried in: half its failed batch, rounded up; 1 (or $true) means alone. A half that
    # passes ships as one release, and one that fails is halved again. Alone from the start turned two failed batches of
    # six into ten single-branch releases.
    $solo = @($q | Where-Object { $_.Solo } | Sort-Object { $_.Urgency -ne 'asap' } -Stable)
    if ($solo.Count) {
        $group = @($solo | Select-Object -First ([Math]::Max(1, [int]$solo[0].Solo)))
        $d = & $go $group $(if ($group.Count -gt 1) { "its batch failed, so $($group.Count) of its branches are tested together" } else { 'its batch failed, so each branch is tested alone' })
        $d.Jump = $true; return $d
    }
    if ($ReleaseNow) { return (& $go $q 'you asked to release now') }

    $rel = @($q | Where-Object { $_.Release })
    if (-not $rel.Count) { return (& $go $q "doesn't reach the app, so there's no release to share") }

    # Locked work comes before the trade below: this release waits for it, however long it takes. Docs still go ahead.
    if ($need.Count) {
        $quick = @($q | Where-Object { -not $_.Release })
        if ($quick.Count) { return (& $go $quick "doesn't reach the app, so it needn't wait for the next release") }
        $names = @($need | ForEach-Object { $_.Branch })
        return @{ Go = @(); WaitFor = $names; WaitMinutes = [Math]::Max(0.5, [double]$need[-1].Remaining); Pinned = $true
                  Why = "you put $($names -join ', ') in this release" }
    }

    $weight = @{ 'asap' = 3.0; 'normal' = 1.0; 'can-wait' = 0.25 }
    $cap = @{ 'normal' = 1.5 * $Cycle; 'can-wait' = 12 * $Cycle }   # longest any queued branch is ever held, over all its holds
    $delayPerMinute = 0.0; $room = [double]::MaxValue
    foreach ($b in $rel) {
        $delayPerMinute += $weight[$b.Urgency]
        $room = [Math]::Min($room, $cap[$b.Urgency] - $b.Waited)
    }
    $best = $null
    $sorted = @($in | Sort-Object { $_.Remaining })
    for ($k = 0; $k -lt $sorted.Count; $k++) {
        $r = [double]$sorted[$k].Remaining
        if ($r -gt $room) { break }
        $spared = 0.0
        for ($i = 0; $i -le $k; $i++) { $spared += $weight[$sorted[$i].Urgency] * ([Math]::Max($Cycle, $r) - $r) }
        $net = $spared + $SaveFactor * $Cycle - $delayPerMinute * $r
        if ($net -gt 0 -and (-not $best -or $net -gt $best.Net)) { $best = @{ Net = $net; R = $r; K = $k } }
    }
    # Counted from the newest branch, so each arrival restarts it. The caps still bound the total.
    $settling = 0.0
    if (-not $best -and $Settle -gt 0) {
        $target = if ($rel | Where-Object { $_.Urgency -ne 'can-wait' }) { $Settle } else { 2 * $Settle }
        $settling = $target - ($rel | ForEach-Object { $_.Waited } | Measure-Object -Minimum).Minimum
        if ($settling -gt $room) { $settling = 0.0 }
    }
    if (-not $best -and $settling -le 0) {
        $why = if ($NoHold -and $registered) { 'an earlier hold missed its work, so there is no second one' }
               elseif (-not $in.Count) { 'no other work is registered' }
               elseif ($sorted[0].Remaining -gt $room -and $sorted[0].Remaining -lt $Cycle) { 'a queued branch has been held long enough' }
               else { 'the next work is too far off to be worth the delay' }
        return (& $go $q $why)
    }
    # Docs and tooling branches take a minute or two and cut no release, so they don't wait with the rest.
    $quick = @($q | Where-Object { -not $_.Release })
    if ($quick.Count) { return (& $go $quick "doesn't reach the app, so it needn't wait for the next release") }
    if (-not $best) {
        return @{ Go = @(); WaitFor = @($rel | ForEach-Object { $_.Branch }); WaitMinutes = [Math]::Max(0.5, $settling)
                  Why = "a follow-up queued in the next $([Math]::Ceiling($settling)) minutes can share this release" }
    }
    $names = @($sorted[0..$best.K] | ForEach-Object { $_.Branch })
    @{ Go = @(); WaitFor = $names; WaitMinutes = $best.R; Why = "sharing one release with $($names -join ', ') saves a $([Math]::Round($Cycle))-minute cycle" }
}

# ---- what to expect ----

# The releases to expect, by replaying Get-ReleaseDecision forward: registered work arrives when it's due, and each release
# takes one cycle plus $Extra for each branch after the first. $Running is $null, or @{ Branches; Release; Elapsed;
# RunMinutes (optional, from Get-RunLength) } for the integration under way.
# Returns @{ Branches; Start; Ready; Slot; Held } for each release, in order: when its tests start and when it's out, from
# now; its place in line for a lock ($null when nothing can be put in it: it's running, or goes ahead of the line); and the
# locked branches it is held for.
function Get-ReleaseForecast($Queue, $Incoming, [double]$Cycle, [bool]$ReleaseNow = $false, $Running = $null, [double]$Extra = 0, [double]$SaveFactor = 2.0, [double]$Settle = 0, [bool]$NoHold = $false, $Pins = $null) {
    $quick = 2.0   # a run that cuts no release
    $q = @($Queue | Where-Object { $_ } | ForEach-Object { $_.Clone() })
    $in = @($Incoming | Where-Object { $_ } | Sort-Object { $_.Remaining })
    $now = 0.0; $place = 0; $held = @(); $p = @{}; if ($Pins) { foreach ($k in $Pins.Keys) { $p[$k] = [int]$Pins[$k] } }
    if ($Running) {
        $length = if (-not $Running.Release) { $quick } elseif ($Running.RunMinutes) { $Running.RunMinutes } else { $Cycle }
        $now = [Math]::Max($(if ($Running.RunMinutes) { 0.1 } else { 1.0 }), $length - $Running.Elapsed)
        if ($Running.Release) { @{ Branches = @($Running.Branches); Start = -$Running.Elapsed; Ready = $now; Slot = $null; Held = @() } }
    }
    $start = 0.0   # when the Waited values in $q were true
    for ($step = 0; $step -lt 40 -and ($q.Count -or $in.Count); $step++) {
        foreach ($b in $q) { $b.Waited += $now - $start }; $start = $now
        foreach ($w in @($in | Where-Object { $_.Remaining -le $now + 0.01 })) {
            $q += @{ Branch = $w.Branch; Urgency = $w.Urgency; Waited = $now - $w.Remaining; Release = $true; Solo = $false }
        }
        $in = @($in | Where-Object { $_.Remaining -gt $now + 0.01 })
        if (-not $q.Count) { $now = $in[0].Remaining; continue }
        $later = @($in | ForEach-Object { @{ Branch = $_.Branch; Urgency = $_.Urgency; Remaining = $_.Remaining - $now } })
        $was = $p; $p = Resolve-Pins $p $q $later
        foreach ($k in @($p.Keys)) { if ($was[$k] -gt $p[$k]) { $place += $was[$k] - $p[$k]; break } }   # moved up: so did the places
        $d = Get-ReleaseDecision $q $later $Cycle $ReleaseNow $SaveFactor $Settle $NoHold $p
        if (-not $d.Go.Count) {
            if ($d.Pinned) { $held = @($held + $d.WaitFor | Select-Object -Unique) }
            $now += $d.WaitMinutes; continue
        }
        $release = [bool]($q | Where-Object { $d.Go -contains $_.Branch -and $_.Release })
        $began = $now; $now += $(if ($release) { $Cycle + $Extra * (@($d.Go).Count - 1) } else { $quick })
        if ($release) {
            @{ Branches = $d.Go; Start = $began; Ready = $now; Slot = $(if (-not $d.Jump) { $place }); Held = @($held | Where-Object { $d.Go -contains $_ }) }
            if (-not $d.Jump -and -not @($p.Keys | Where-Object { $d.Go -notcontains $_ -and $p[$_] -eq 0 }).Count) { $place++ }
            $p = Step-Pins $p $d.Go ([bool]$d.Jump); $held = @()
        } else { foreach ($b in $d.Go) { $p.Remove($b) } }
        $q = @($q | Where-Object { $d.Go -notcontains $_.Branch }); $ReleaseNow = $false
        if ($release) { $NoHold = $false }   # a new queue starts afresh; a docs run is no release
    }
}
