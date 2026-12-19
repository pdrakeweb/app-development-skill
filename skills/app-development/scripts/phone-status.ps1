# Phone status (references/parallel-development.md section 10): a states-only summary of the board for the owner's
# home-screen widget, kept in a secret GitHub gist. Needs PowerShell 7 and, to publish, gh signed in with the gist scope
# (gh auth login's default). Copy it into the project, dot-source it from the watcher, and call Publish-PhoneStatus after
# every board update. Get-PhoneStatus, Get-PhoneStatusSignature and Test-PhoneStatusDue are pure; Publish-PhoneStatus
# sends from a thread job and keeps its own state in $script:PhoneStatus.

# One board's summary. Counts, versions and times only: no titles, branches, sessions or details, because anyone with
# the gist's link can read it.
# $Board is the board data (section 10): repo, latest, holding, checked; working (each with status and late), queue and
# testing (any items); history, newest first (when in UTC, branch, outcome); releases, the forecast (version, running,
# start, at, branches). $Blocked: the watcher can't start a run (its preconditions failed). $Now: UTC.
function Get-PhoneStatus($Board, [bool]$Blocked = $false, [datetime]$Now = [datetime]::UtcNow) {
    $iso = { param($t) if (-not $t) { $null } elseif ("$t" -match '(Z|[+-]\d\d:?\d\d)$') { "$t" } else { "${t}Z" } }
    $utc = {
        param($t) $d = [datetimeoffset]::MinValue
        if ($t -and [datetimeoffset]::TryParse("$t", [cultureinfo]::InvariantCulture, [Globalization.DateTimeStyles]::AssumeUniversal, [ref]$d)) { $d.UtcDateTime }
    }
    $hist = @($Board.history | Where-Object { $_ })
    $queue = @($Board.queue | Where-Object { $_ }); $testing = @($Board.testing | Where-Object { $_ })
    $working = @($Board.working | Where-Object { $_ }); $next = @($Board.releases | Where-Object { $_ })[0]
    $live = @(@($queue) + @($testing) | ForEach-Object { "$($_.branch)" })
    # A branch's newest outcome decides whether it needs a fix; queueing it again takes it out of that lane.
    $newest = @{}; foreach ($h in $hist) { if (-not $newest.ContainsKey("$($h.branch)")) { $newest["$($h.branch)"] = $h } }
    $fix = @($newest.Values | Where-Object { "$($_.outcome)" -match '^(reverted|rejected)' -and $live -notcontains "$($_.branch)" }).Count
    $released = @($hist | Where-Object { $Board.latest -and "$($_.outcome)" -eq "released $($Board.latest)" })
    $week = @($hist | Where-Object { "$($_.outcome)" -match '^released' -and (& $utc $_.when) -gt $Now.AddDays(-7) } |
        ForEach-Object { "$($_.outcome)" } | Select-Object -Unique).Count
    [ordered]@{
        v = 1; repo = "$($Board.repo)"; latest = $Board.latest; latestAt = $(if ($released.Count) { & $iso $released[0].when }); week = $week
        working = $working.Count; late = @($working | Where-Object { $_.status -eq 'busy' -and $_.late }).Count
        waiting = @($working | Where-Object { $_.status -eq 'paused' }).Count
        queued = $queue.Count; testing = $testing.Count; fix = $fix
        holding = [bool]$Board.holding; blocked = $Blocked
        next = $(if ($next) { [ordered]@{ version = $next.version; running = [bool]$next.running; start = $next.start; at = $next.at; count = @($next.branches).Count } })
        checked = $(if ($Board.checked) { "$($Board.checked)" } else { $Now.ToString('yyyy-MM-ddTHH:mm:ssZ') })
    }
}

# What counts as a change: everything but the heartbeat ("checked") and the forecast's start and end, which drift on
# every poll.
function Get-PhoneStatusSignature($Status) {
    $s = [ordered]@{}; foreach ($k in $Status.Keys) { if ($k -ne 'checked') { $s[$k] = $Status[$k] } }
    if ($s.next) { $s.next = [ordered]@{ version = $s.next.version; running = $s.next.running; count = $s.next.count } }
    $s | ConvertTo-Json -Depth 4 -Compress
}

# Whether to send now. $State: @{ Sig; Sent; Retry } of the last send. A change goes at once; the same summary goes
# again after $HeartbeatMinutes, so the widget can tell a quiet watcher from a dead one. Nothing before $State.Retry.
function Test-PhoneStatusDue($State, [string]$Signature, [datetime]$Now, [double]$HeartbeatMinutes = 15) {
    if ($Now -lt $State.Retry) { return $false }
    ($Signature -ne $State.Sig) -or (($Now - $State.Sent).TotalMinutes -ge $HeartbeatMinutes)
}

$script:PhoneStatus = @{ Sig = ''; Sent = [datetime]::MinValue; Retry = [datetime]::MinValue; Job = $null; Gh = $null; Said = $false }

# Send the summary when it's due. Returns at once: gh runs in a thread job, so a slow or failing gh never holds up a
# poll, and its result is read on the next call. A failure is logged and retried after 5 minutes.
# - One gist for every watcher on the machine, one file per repository (<repo>.json). Its id: $env:COORDINATOR_STATUS_GIST,
#   or the file $IdFile, outside any repository. With neither, the first send creates a secret gist, saves its id there,
#   logs it and hands it to -Notify once, so the owner can give it to the widget. Delete the file to start a new gist.
# - -Log and -Notify each take one message.
function Publish-PhoneStatus($Board, [bool]$Blocked = $false, [scriptblock]$Log = { param($m) Write-Host $m },
    [scriptblock]$Notify = { param($m) }, [string]$IdFile = (Join-Path $HOME '.coordinator-status/gist-id')) {
    $p = $script:PhoneStatus
    if (-not $p.Gh) { $p.Gh = (Get-Command gh -ErrorAction SilentlyContinue).Source }
    if (-not $p.Gh) { if (-not $p.Said) { & $Log 'STATUS: gh is not on PATH, so the phone status is off.'; $p.Said = $true }; return }
    $now = [datetime]::UtcNow
    if ($p.Job) {
        if ($p.Job.State -eq 'Running') { return }
        $out = "$(Receive-Job $p.Job -ErrorAction SilentlyContinue)".Trim(); Remove-Job $p.Job -Force; $p.Job = $null
        if ($out -match '^CREATED ([0-9a-f]{20,})$') {
            New-Item -ItemType Directory -Force (Split-Path $IdFile) | Out-Null; Set-Content $IdFile $Matches[1] -Encoding utf8
            & $Log "STATUS: created the phone status gist $($Matches[1]); its id is in $IdFile."
            & $Notify "Phone status gist for the build widget: $($Matches[1])"
        } elseif ($out -ne 'OK') {
            & $Log "STATUS: publish failed, retrying in 5 minutes: $out"; $p.Sig = ''; $p.Retry = $now.AddMinutes(5); return
        }
    }
    $status = Get-PhoneStatus $Board $Blocked $now
    $sig = Get-PhoneStatusSignature $status
    if (-not (Test-PhoneStatusDue $p $sig $now)) { return }
    $id = if ($env:COORDINATOR_STATUS_GIST) { $env:COORDINATOR_STATUS_GIST } elseif (Test-Path $IdFile) { (Get-Content $IdFile -Raw).Trim() }
    $file = (($status.repo.ToLowerInvariant() -replace '[^a-z0-9._-]', '-') + '.json')
    $p.Sig = $sig; $p.Sent = $now
    $p.Job = Start-ThreadJob -ArgumentList $p.Gh, $id, $file, ($status | ConvertTo-Json -Depth 4 -Compress) -ScriptBlock {
        param($gh, $id, $file, $json)
        $body = [ordered]@{ files = @{ $file = @{ content = $json } } }
        if (-not $id) { $body.description = 'status'; $body.public = $false }
        $tmp = [IO.Path]::GetTempFileName()
        try {
            [IO.File]::WriteAllText($tmp, ($body | ConvertTo-Json -Depth 4 -Compress), [Text.UTF8Encoding]::new($false))
            $res = if ($id) { & $gh api -X PATCH "gists/$id" --input $tmp --silent 2>&1 } else { & $gh api -X POST gists --input $tmp --jq .id 2>&1 }
            $text = (($res | Out-String).Trim() -replace '\s+', ' ')
            if ($LASTEXITCODE) { "FAILED $text" } elseif ($id) { 'OK' } else { "CREATED $text" }
        } finally { Remove-Item $tmp -ErrorAction SilentlyContinue }
    }
}
