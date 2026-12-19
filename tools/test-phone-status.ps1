# Checks the pure half of scripts/phone-status.ps1 (no gh, no network). Run after changing it:
# pwsh -NoProfile -File tools/test-phone-status.ps1
. (Join-Path $PSScriptRoot '../skills/app-development/scripts/phone-status.ps1')
$script:bad = 0
function Check([string]$name, $got, $want) {
    if ("$got" -eq "$want") { Write-Host "ok    $name" } else { $script:bad++; Write-Host "FAIL  $name`: got '$got', want '$want'" }
}
$now = [datetime]::new(2026, 12, 18, 20, 0, 0, [DateTimeKind]::Utc)
function Entry($hoursAgo, $branch, $outcome) { [ordered]@{ when = $now.AddHours(-$hoursAgo).ToString('yyyy-MM-dd HH:mm'); branch = $branch; outcome = $outcome; title = 'Secret title'; detail = 'abc123' } }
$board = [ordered]@{ repo = 'Ember'; latest = 'v1.4.1'; holding = $true; checked = '2026-12-18T19:59:30Z'
    working = @(
        [ordered]@{ branch = 'a'; title = 'Secret title'; status = 'busy'; late = $true }
        [ordered]@{ branch = 'b'; title = 'Secret title'; status = 'paused'; late = $false }
        [ordered]@{ branch = 'c'; title = 'Secret title'; status = 'busy'; late = $false })
    queue = @([ordered]@{ branch = 'q1'; title = 'Secret title' }); testing = @()
    history = @((Entry 2 x 'released v1.4.1'), (Entry 2 y 'released v1.4.1'), (Entry 3 z 'reverted'), (Entry 4 q1 'rejected (conflict)'),
        (Entry 48 w 'released v1.4.0'), (Entry 216 v 'released v1.3.9'), (Entry 1 '-' 'skipped'))
    releases = @([ordered]@{ version = 'v1.4.2'; running = $false; start = '2026-12-18T20:10:00Z'; at = '2026-12-18T20:30:00Z'; branches = @('q1', 'a') }) }

$s = Get-PhoneStatus $board $false $now
Check 'in progress' $s.working 3
Check 'late: busy and past due' $s.late 1
Check 'waiting for the owner' $s.waiting 1
Check 'queued' $s.queued 1
Check 'testing, none' $s.testing 0
Check 'needs a fix: reverted counts, a rejected branch queued again does not' $s.fix 1
Check 'releases in the last 7 days' $s.week 2
Check 'latest release time is UTC' $s.latestAt '2026-12-18 18:00Z'
Check 'next release' "$($s.next.version) $($s.next.count) $($s.next.running)" 'v1.4.2 2 False'
Check 'holding' $s.holding 'True'
Check 'heartbeat time' $s.checked '2026-12-18T19:59:30Z'
$json = $s | ConvertTo-Json -Depth 4 -Compress
Check 'no titles, branches or details in it' ($json -match 'Secret|"branch|abc123|q1') 'False'

$empty = Get-PhoneStatus ([ordered]@{ repo = 'OpenHelm' }) $true $now
Check 'an empty board counts nothing' "$($empty.working)$($empty.queued)$($empty.testing)$($empty.fix)$($empty.week)" '00000'
Check 'an empty board has no next release' ($null -eq $empty.next) 'True'
Check 'blocked' $empty.blocked 'True'

$sig = Get-PhoneStatusSignature $s
$drift = Get-PhoneStatus $board $false $now; $drift.checked = '2026-12-18T20:00:30Z'; $drift.next.at = '2026-12-18T20:33:00Z'; $drift.next.start = '2026-12-18T20:12:00Z'
Check 'a drifting heartbeat and forecast is no change' ((Get-PhoneStatusSignature $drift) -eq $sig) 'True'
$board.queue = @()
Check 'a lane count is a change' ((Get-PhoneStatusSignature (Get-PhoneStatus $board $false $now)) -eq $sig) 'False'

$state = @{ Sig = $sig; Sent = $now.AddMinutes(-5); Retry = [datetime]::MinValue }
Check 'same summary, 5 minutes on: wait' (Test-PhoneStatusDue $state $sig $now) 'False'
Check 'same summary, 15 minutes on: heartbeat' (Test-PhoneStatusDue $state $sig $now.AddMinutes(10)) 'True'
Check 'a change goes at once' (Test-PhoneStatusDue $state 'other' $now) 'True'
$state.Retry = $now.AddMinutes(3)
Check 'nothing before the retry time, even a change' (Test-PhoneStatusDue $state 'other' $now) 'False'
Check 'after the retry time' (Test-PhoneStatusDue $state 'other' $now.AddMinutes(4)) 'True'

if ($script:bad) { Write-Host "$script:bad failed"; exit 1 }
