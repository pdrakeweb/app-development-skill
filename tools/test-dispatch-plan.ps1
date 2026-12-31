# Checks skills/dispatch/scripts/dispatch-plan.ps1. Run after changing it, on both PowerShells where you have them:
#   pwsh -NoProfile -File tools/test-dispatch-plan.ps1
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools/test-dispatch-plan.ps1
$script:Plan = Join-Path $PSScriptRoot '../skills/dispatch/scripts/dispatch-plan.ps1'
. $script:Plan
$script:bad = 0
function Check([string]$name, $got, $want) {
    if ("$got" -eq "$want") { Write-Host "ok    $name" } else { $script:bad++; Write-Host "FAIL  $name`: got '$got', want '$want'" }
}
$opus = 'claude-opus-5-6'; $sonnet = 'claude-sonnet-5-6'
function Size([string]$text) { $p = Get-DispatchPlan $text $opus 'max'; "$($p.Tier)/$($p.Effort)" }
$long = 'Please change the list so that ' + ('it shows more of each item ' * 15)

# Light: words and looks, nothing protected
Check 'typo' (Size 'Fix the typo in the splash page title') 'light/low'
Check 'layout' (Size 'Make the border around the cards thinner') 'light/low'
Check 'shorter' (Size 'Shorter welcome step') 'light/low'
Check 'should read' (Size 'The button should read Done') 'light/low'
Check 'say instead' (Size 'The Share button should say Send instead of Share') 'light/low'
Check 'the Send button is not a send feature' (Size 'The Send button should read Share') 'light/low'
Check 'long light request' (Size ('Rename the heading on the first page ' * 4)) 'light/medium'
# Standard
Check 'ordinary feature' (Size 'Add a filter to the list') 'standard/medium'
Check 'a title search is not a title change' (Size 'Add a title search to the library') 'standard/medium'
Check 'comments on photos is not a code comment' (Size 'Let people comment on photos') 'standard/medium'
Check 'wide but ordinary' (Size 'Rework all screens to use the new card layout') 'standard/high'
Check 'design tokens and pinning are not security' (Size 'Use the colour tokens on the list and pin the header') 'light/low'
# Protected areas
Check 'wording next to a protected area is never light' (Size 'The unlock button should read Open') 'standard/medium'
Check 'looks of a protected screen' (Size 'Make the border on the backup page thinner') 'standard/medium'
Check 'renaming a database column is not wording' (Size 'Rename the title column in the database') 'deep/high'
Check 'encrypting is not looks' (Size 'Fix the padding when you encrypt a block') 'deep/high'
Check 'sync' (Size 'Send changes to the other device over sync') 'deep/high'
Check 'migration is wide and protected' (Size 'Add a column to the database with a migration') 'deep/xhigh'
Check 'money' (Size 'Refund a purchase from the orders page') 'deep/high'
Check 'PIN' (Size 'Ask for the PIN again after ten minutes') 'deep/high'
Check 'AI prompt' (Size 'Change the prompt so it repeats itself less') 'deep/high'
Check 'wide and risky' (Size 'Redesign pairing and sync across the app') 'deep/xhigh'
Check 'long ordinary request goes up a tier' (Size $long) 'deep/high'

# Compact window: null is the project's own setting
function Window([string]$text, $own = $opus) { "$((Get-DispatchPlan $text $own 'max').CompactWindow)" }
Check 'window: standard keeps the default' (Window 'Add a filter to the list') ''
Check 'window: deep' (Window 'Ask for the PIN again after ten minutes') '500000'
Check 'window: deep and loops' (Window 'Change the prompt so it repeats itself less') '750000'
Check 'window: deep and wide' (Window 'Redesign pairing and sync across the app') '750000'
Check 'window: xhigh and loops' (Window 'Rework the prompt, sync and backup across the app') '1000000'
Check 'window: capped keeps the default' (Window 'Change the prompt so it repeats itself less' $sonnet) ''

# What the dispatching session can start
function Cap([string]$text, $own, $effort = 'max') { $p = Get-DispatchPlan $text $own $effort; "$($p.Capped) $($p.Model) $($p.Effort)" }
Check 'cap: strong enough' (Cap 'Encrypt the notes' $opus) "False $opus high"
Check 'cap: a stronger family is fine too' (Cap 'Encrypt the notes' 'claude-fable-5-2') "False $opus high"
Check 'cap: deep work from the middle model asks' (Cap 'Encrypt the notes' $sonnet) "True $sonnet high"
Check 'cap: standard work from the cheapest model asks' (Cap 'Add a filter to the list' 'claude-haiku-5-5') 'True claude-haiku-5-5 medium'
Check 'cap: unknown own model, deep: asks' (Cap 'Encrypt the notes' '') "True $sonnet high"
Check 'cap: unknown own model, light: goes' (Cap 'Fix the typo' '') 'False claude-haiku-5-5 low'
Check 'cap: deep at a lower effort asks' (Cap 'Encrypt the notes' $opus 'medium') "True $opus medium"
Check 'cap: ordinary work at a lower effort goes, and says so' (Cap 'Add a filter to the list' $opus 'low') "False $sonnet low"
Check 'cap: what it needs is said' (Get-DispatchPlan 'Encrypt the notes' $sonnet 'max').Needs "$opus at high effort"
Check 'discussion is never light' (Get-DispatchPlan 'The wording on the button' $opus 'max' $true).Tier 'standard'

# Projects
$tmp = Join-Path ([IO.Path]::GetTempPath()) "dispatch test $PID"
function New-Repo([string]$path) {
    New-Item -ItemType Directory -Force $path | Out-Null
    git -C $path init -q -b main 2>$null; git -C $path -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false commit -q --allow-empty -m one 2>$null
}
function Has([string]$folder, [string]$text = 'Add a filter') { Get-Dispatch $text $folder $opus 'max' $false }
try {
    $bare = Join-Path $tmp 'bare'; New-Repo $bare
    $p = Has $bare
    Check 'no pipeline: a git repository on main' "$($p.Project.Git) $($p.Project.Commits) $($p.Project.Base)" 'True True main'
    Check 'no pipeline: nothing else is claimed' "[$($p.EtaMinutes)$($p.NextRelease)$($p.Project.Work)$($p.Project.State)$($p.Project.Config)] $($p.Project.WorkerRules)" '[] False'
    git -C $bare tag v1.2.3
    Check 'tags without a pipeline give no release number' "$((Has $bare).NextRelease)" ''

    $app = Join-Path $tmp 'app-two'; New-Repo $app
    git -C $bare worktree add -q (Join-Path $tmp 'bare-side') -b side 2>$null
    Check 'parent folder: lists projects, not worktrees' ((Has $tmp).Project.Repos -join ',') 'app-two,bare'
    Check 'parent folder: the one that is named' ((Has $tmp 'In bare, add a filter').Project.Repos -join ',') 'bare'
    Check 'parent folder: not a repository' (Has $tmp).Project.Git 'False'

    # A pipeline. State is in the main checkout only; ask from the worktree.
    $st = Join-Path $bare '.pipeline/state'; New-Item -ItemType Directory -Force $st | Out-Null
    Set-Content (Join-Path $st 'estimates.csv') (@('"branch","actual"') + (1..10 | ForEach-Object { "`"b$_`",`"$_`"" }))
    Set-Content (Join-Path $st 'run-times.csv') '"kind","minutes"', '"release","9"', '"docs","1"', '"release","11"', '"release","10"'
    Set-Content (Join-Path $bare 'CLAUDE.md') '### Feature Worker rules'
    $p = Has (Join-Path $tmp 'bare-side')
    Check 'pipeline: time and release, from a worktree' "$($p.EtaMinutes) $($p.NextRelease)" '16 1.2.4'
    $csv = Join-Path $st 'estimates.csv'; $whole = Get-Content $csv
    Set-Content $csv (@('"branch","actual"') + (1..10 | ForEach-Object { "`"b$_`",`"$($_ + 0.4)`"" }))
    Check 'pipeline: minutes with decimals count' "$((Has $bare).EtaMinutes)" '16'; Set-Content $csv $whole
    Check 'pipeline: worker rules are found' (Has $bare).Project.WorkerRules 'True'
    Check 'a discussion gets no time' "$((Get-Dispatch 'Add a filter' $bare $opus 'max' $true).EtaMinutes)" ''
    Set-Content (Join-Path $st 'dispatches.csv') (@('"branch","tier"') + (1..5 | ForEach-Object { "`"b$_`",`"standard`"" }))
    Check 'pipeline: 5 of the same tier are used alone' "$((Has $bare).EtaMinutes)" '13'

    # The project's own file
    $cfg = Join-Path $app '.claude/dispatch.json'; New-Item -ItemType Directory -Force (Split-Path $cfg) | Out-Null
    Set-Content $cfg '{ "areas": { "walking into walls": "boundary|collision", "money": null }, "loops": ["walking into walls"], "models": { "deep": "claude-opus-9" }, "presets": { "750000": "App 750k" }, "base": "trunk" }'
    $p = Has $app 'Move the boundary closer'
    Check 'config: own area, model, window and base' "$($p.Tier) $($p.Model) $($p.CompactWindow) $($p.Preset) $($p.Project.Base)" 'deep claude-opus-9 750000 App 750k trunk'
    Check 'config: null turns an area off' (Has $app 'Refund a purchase from the orders page').Tier 'standard'
    foreach ($case in @('{ nope', '{ "area": {} }', '{ "areas": { "x": "(" } }', '{ "models": { "huge": "m" } }')) {
        Set-Content $cfg $case
        $said = try { Has $app | Out-Null; 'nothing' } catch { 'an error' }
        Check "config: $case is an error" $said 'an error'
    }

    # The script itself, in this same PowerShell, with words a shell would mangle
    $exe = (Get-Process -Id $PID).Path; $file = Join-Path $tmp 'request.txt'
    [IO.File]::WriteAllText($file, 'The "Save" button should read $5 `now` & go')
    $out = & $exe -NoProfile -ExecutionPolicy Bypass -File $script:Plan -RequestFile $file -Project $bare -Own $opus -Json | ConvertFrom-Json
    Check 'script: quotes, $ and backticks in a file' "$($out.Tier) $($out.Words)" 'light 9'
    $raw = & $exe -NoProfile -ExecutionPolicy Bypass -File $script:Plan -Request 'Add a filter' -Project $app.Replace('app-two', 'bare') -Own $opus -Json
    Check 'script: what is absent is null, never {}' ("$raw" -match '\{\}') 'False'
    & $exe -NoProfile -ExecutionPolicy Bypass -File $script:Plan -Json 2>$null | Out-Null
    Check 'script: no request fails' $LASTEXITCODE '1'
} finally { Remove-Item -Recurse -Force -LiteralPath $tmp -ErrorAction SilentlyContinue }

if ($script:bad) { Write-Host "`n$($script:bad) FAILED"; exit 1 }
Write-Host "`nall passed ($($PSVersionTable.PSVersion))"
