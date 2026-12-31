# A stand-in for the claude command, for the pipeline's rehearsal: it does what a headless run is told to, without a model.
# claude.exe beside it (built by test-pipeline.ps1) starts it with its arguments in a JSON file, STANDIN_ARGS.
#   the coordinator   follows skills/integrate/SKILL.md step by step, mechanically. It rejects every conflict.
#   a delivery        writes the message to messages.log beside this file, and answers SENT
#   a fixer           notes that it was started, and stops
#   remote-control    waits for Ctrl+C
# STANDIN_CRASH set: the coordinator ends without a word, as a crashed run would. 1: at once. merged: with the batch merged.
# hang: in the middle of a merge, and only when it's stopped. pushed: with everything done but the history.
$ErrorActionPreference = 'Stop'
$given = @(Get-Content $env:STANDIN_ARGS -Raw | ConvertFrom-Json); $all = $given -join ' '
$note = { param($text) Add-Content (Join-Path $PSScriptRoot 'messages.log') $text }
if ($given[0] -eq 'remote-control') { & $note "remote-control in $PWD"; Start-Sleep 600; exit 1 }
$prompt = $given[[array]::IndexOf($given, '-p') + 1]
if ($prompt -match '(?s)^Deliver one message.*''(?<to>[^'']+)''.*<<<MESSAGE\s(?<text>.*)\sMESSAGE>>>') { & $note "TO $($Matches.to): $($Matches.text)"; 'SENT'; exit 0 }
if ($prompt -match '^You are a Feature Worker') { & $note "FIXER in $PWD"; exit 0 }
if ($prompt -notmatch 'Release Coordinator\. Read (?<book>\S+) and follow it exactly\. The batch: (?<batch>.+)$') { & $note "UNKNOWN $all"; exit 3 }
$batch = @($Matches.batch.Trim() -split '\s+')
if (-not (Test-Path $Matches.book)) { & $note "NO RUNBOOK at $($Matches.book)"; exit 4 }
if ($env:STANDIN_CRASH -eq '1') { 'crashed'; exit 9 }

$pipe = Join-Path $PWD '.claude/pipeline.ps1'; $history = '.pipeline/logs/integration-history.md'
function P { $out = @(& pwsh -NoProfile -File $pipe @args 2>&1 | ForEach-Object { "$_" }); $script:code = $LASTEXITCODE; $out }
function G { $out = @(git @args 2>&1 | ForEach-Object { "$_" }); $script:code = $LASTEXITCODE; $out }
function Must { $out = G @args; if ($script:code) { throw "git $($args -join ' '): $($out -join ' ')" }; $out }
$lines = [Collections.Generic.List[string]]::new()
function Say($branch, $outcome, $detail) { $lines.Add("$((Get-Date).ToUniversalTime().ToString('yyyy-MM-dd HH:mm:ss'))Z | $branch | $outcome | $detail") }
function Stop-Here { New-Item -ItemType Directory -Force (Split-Path $history) | Out-Null; Add-Content $history $lines; $lines; exit 0 }

$ts = (Get-Date).ToUniversalTime().ToString('yyyyMMddTHHmmssZ'); $logs = ".pipeline/logs/integrate-$ts"; New-Item -ItemType Directory -Force $logs | Out-Null
$ready = P preflight
if ($code) { Say '-' 'skipped' "$ready"; Stop-Here }
$null = "$ready" -match 'trunk (?<t>\S+) on (?<r>\S+)$'; $trunk = $Matches.t; $remote = $Matches.r
$null = Must fetch $remote --prune --no-tags "+refs/heads/${trunk}:refs/remotes/$remote/$trunk" '+refs/tags/ready/*:refs/app-pipeline/ready/*'
$null = G fetch $remote --no-tags 'refs/tags/v*:refs/tags/v*'
$null = Must merge --ff-only "$remote/$trunk"
$ready = P preflight; if ($code) { Say '-' 'skipped' "$ready"; Stop-Here }
$base = "$(Must rev-parse HEAD)"; $merged = @()

# True when the push arrived. If not, nothing of the batch stays on the trunk, and it's tried again.
function Push-Trunk([string]$tag) {
    $said = if ($tag) { G push --atomic $remote $trunk $tag } else { G push $remote $trunk }
    if (-not $code) { return $true }
    $null = G fetch $remote --no-tags "+refs/heads/${trunk}:refs/remotes/$remote/$trunk"
    if (-not $code) { $null = G merge-base --is-ancestor HEAD "$remote/$trunk"; if (-not $code) { return $true } }
    if ($tag) { $null = Must tag -d $tag }
    $null = Must reset --keep $base; foreach ($b in $merged) { Say $b.Branch 'infra' "the push failed: $($said[0])" }
    $false
}
function Write-Report($b, $step, $reverted, $why) {
    $wt = ".pipeline/report-$ts-$($b.Sha.Substring(0, 7))"
    $null = Must worktree add --detach $wt $b.Sha
    "# Integration failed`n`n- **Branch:** $($b.Branch), ready commit $($b.Sha)`n- **Failed step:** $step`n- **Reverted:** $reverted`n`n$why" | Set-Content "$wt/INTEGRATION_FAILURE.md"
    $null = Must -C $wt add INTEGRATION_FAILURE.md
    $null = Must -C $wt commit -m 'Integration failed: see INTEGRATION_FAILURE.md'
    $null = Must -C $wt push $remote "HEAD:refs/heads/$($b.Branch)"
    $null = Must worktree remove $wt
    P dequeue $b.Branch $b.Sha | Out-Null
}
foreach ($item in $batch) {
    $b = @{ Branch = ($item -split '@')[0]; Sha = ($item -split '@')[1]; Reapplied = @() }
    if (-not ((Must ls-remote $remote "refs/tags/ready/$($b.Branch)") -match $b.Sha)) { Say $b.Branch 'skipped' 'no longer queued'; continue }
    $b.Pre = "$(Must rev-parse HEAD)"; $conflict = $false
    foreach ($r in (P reverts $b.Branch | Where-Object { $_ })) {
        $null = G revert --no-edit $r; if ($code) { $null = G revert --abort; $conflict = $true; break }
        $b.Reapplied += "$(Must rev-parse HEAD)"
    }
    if ($env:STANDIN_CRASH -eq 'hang') { $null = G merge --no-ff --no-commit $b.Sha -m "Integrate $($b.Branch) (ready $($b.Sha.Substring(0, 7)))"; Start-Sleep 900 }
    if (-not $conflict) {
        $said = G merge --no-ff $b.Sha -m "Integrate $($b.Branch) (ready $($b.Sha.Substring(0, 7)))"
        if ($code) { $files = (G diff --name-only --diff-filter=U) -join ', '; $null = G merge --abort; $conflict = $true }
        elseif ("$said" -match 'Already up to date') { P dequeue $b.Branch $b.Sha | Out-Null; Say $b.Branch 'merged (no release)' 'already in the trunk'; continue }
    }
    if ($conflict) { $null = Must reset --keep $b.Pre; Write-Report $b 'merge' 'no' "Conflicts in $files"; Say $b.Branch 'rejected (conflict)' $files; continue }
    $b.Merge = "$(Must rev-parse HEAD)"
    $t = P trailers -From $b.Pre -Ready $b.Sha
    if ($code) { $null = Must reset --keep $b.Pre; Write-Report $b 'trailers' 'no' "$t"; Say $b.Branch 'rejected (conflict)' "$t"; continue }
    $merged += $b
}
if (-not $merged.Count) { Stop-Here }
if ($env:STANDIN_CRASH -eq 'merged') { 'crashed'; exit 9 }

$suite = @('suite', '-LogDir', "$logs/suite", '-Base', $base); P @suite -PlanOnly | Out-Null
$release = (Get-Content "$logs/suite/RELEASE.txt" -Raw).Trim() -eq 'yes'; $names = $merged.Branch -join ','
if ($release) {
    $level = P level -Base $base -Branches $names
    $name, $build, $file = "$(P bump -Level $level[0])" -split ' '
    if ($file -ne '-') { $null = Must commit -m "Release v${name}: $names" -- $file }
    P @suite -Release -Level $level[0] | Out-Host
} else { P @suite | Out-Host }
$result = $code; $failed = if ($result) { ((Get-Content "$logs/suite/FAILED.txt") -join '; ') }
if ($result -eq 2) { $null = Must reset --keep $base; foreach ($b in $merged) { Say $b.Branch 'infra' $failed }; Stop-Here }
if ($result -and $merged.Count -gt 1) { $null = Must reset --keep $base; foreach ($b in $merged) { Say $b.Branch 'split' $failed }; Stop-Here }
if ($result) {
    $b = $merged[0]; $null = Must reset --keep $b.Merge; $null = Must revert -m 1 $b.Merge --no-edit
    $again = @($b.Reapplied); [array]::Reverse($again); foreach ($r in ($again | Where-Object { $_ })) { $null = Must revert --no-edit $r }
    if (Must diff --stat $b.Pre HEAD) { throw 'the revert left something behind' }
    if (-not (Push-Trunk)) { Stop-Here }
    Write-Report $b 'suite' "yes, merge $($b.Merge)" $failed
    Say $b.Branch 'reverted' $failed; Stop-Here
}
if ($release) { $null = Must tag -a "v$name" -m "v$name ($($level[0])): integrates $names." }
if (-not (Push-Trunk $(if ($release) { "v$name" }))) { Stop-Here }
foreach ($b in $merged) { P dequeue $b.Branch $b.Sha | Out-Null; $b.Gone = "$(P remove-worktree $b.Branch)" }
if ($env:STANDIN_CRASH -eq 'pushed') { 'crashed'; exit 9 }
if ($release) {
    P tests -Passed -LogDir "$logs/suite" | Out-Null; P artifacts $name | Out-Null
    $passed = "$(@(Get-Content "$logs/suite/TESTS.txt" -ErrorAction SilentlyContinue) -match '^passed: ')"
    foreach ($b in $merged) { Say $b.Branch "released v$name" "$($level[0]); $passed; $($b.Gone)" }
}
else { foreach ($b in $merged) { Say $b.Branch 'merged (no release)' $b.Gone } }
Stop-Here
