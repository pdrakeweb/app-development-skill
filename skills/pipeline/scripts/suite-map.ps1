# Which checks and which device tests a change calls for, from the one list in .claude/pipeline.json (suite.rules). Dot-source it
# after common.ps1. integration-suite.ps1 runs by it, release-level.ps1 decides by it what can't be a point, and
# release-tests.ps1 explains it: one list, so the three can't disagree.
#
# A check with a layer is a device test, for releases only, after everything else has passed:
#   core      short and broad: every minor and major release
#   feature   one area in depth: a minor release whose changed files' rules name it, or with a changed file no rule knows
#   super     only in the super-suite, which is every check there is: a major release, a rule that says "super", or the owner
#             asked (work super)
# A point release runs none of them. A changed file no rule knows is named in the report on every release.
# A feature suite can be a part of a core check's own command ("in": "<that check>"), which then reads PIPELINE_SUITES. It saves
# setting the devices up once per suite.
$Layers = 'core', 'feature', 'super'

function Get-SuiteChecks($Pipe) {
    $checks = @($Pipe.Settings.suite.checks | Where-Object { $_ })
    # Only the test command, when the project hasn't said more.
    if (-not $checks.Count -and $Pipe.Settings.test) { $checks = @(@{ name = 'tests'; run = $Pipe.Settings.test }) }
    $checks
}
# The order they run in: the slow ones last, since there's no use in one after a quick check has failed.
function Get-LayerRank($Check) { if ($Check.layer) { 1 + [array]::IndexOf($Layers, $Check.layer) } else { 0 } }

# One entry a changed file: File, Checks (the ones without a layer), Suites (names, or all, or super), App, Why, ByHand, Known.
function Get-Reach($Pipe, [string]$Base, [string]$Head = 'HEAD') {
    $files = @(git diff --name-only --no-renames $Base $Head)      # a file that moved away counts too
    if ($LASTEXITCODE -ne 0) { throw "git diff $Base $Head failed" }
    $checks = Get-SuiteChecks $Pipe
    $plain = @($checks | Where-Object { -not $_.layer } | ForEach-Object { $_.name }); $layered = @($checks | Where-Object { $_.layer }).Count
    # The project's rules first, then these. The first match wins, so order matters: a Markdown file the app itself reads
    # needs a rule of its own above the one for documents.
    $rules = @($Pipe.Settings.suite.rules | Where-Object { $_ }) + @(
        # Only what is surely a document. Text files and pictures aren't: requirements.txt or an icon can break the app.
        @{ match = '\.md$|(^|/)LICENSE(\.txt)?$'; checks = @(); app = $false; why = 'a document' }
        @{ match = '^(docs|\.claude|\.github|\.vscode)/|^\.(gitignore|gitattributes|editorconfig|worktreeinclude)$'; checks = @(); app = $false; why = 'documents, pipeline or repository settings' }
    )
    foreach ($f in $files) {
        $rule = $rules | Where-Object { $f -match $_.match } | Select-Object -First 1
        $known = [bool]$rule
        if (-not $known) { $rule = @{ checks = $plain; suites = @(if ($layered) { 'all' }); app = $true; why = 'NO RULE FOR THIS PATH: everything' } }
        [pscustomobject]@{ File = $f; Known = $known; App = [bool]$rule.app; Why = "$($rule.why)"; ByHand = "$($rule.byHand)"
            Checks = @($rule.checks | Where-Object { $_ }); Suites = @($rule.suites | Where-Object { $_ }) }
    }
}

function Format-Files($Reach) { $n = @($Reach); "$(@($n | Select-Object -First 3 | ForEach-Object { $_.File }) -join ', ')$(if ($n.Count -gt 3) { " and $($n.Count - 3) more" })" }

# The device tests for a release: Tests (point, core or super), Suites (the feature suites that run), Run (the names of the
# checks with a layer that run), Why, NotTested (what a reader could think was tested and wasn't) and NoRule (the changed files
# no rule knows). Nothing when the project has no check with a layer.
function Select-Tests($Pipe, $Reach, [string]$Level, [bool]$Asked) {
    $checks = @(Get-SuiteChecks $Pipe | Where-Object { $_.layer }); if (-not $checks.Count) { return }
    $core = @($checks | Where-Object { $_.layer -eq 'core' }); $features = @($checks | Where-Object { $_.layer -eq 'feature' })
    $Reach = @($Reach | Where-Object { $_ })
    $super = @($Reach | Where-Object { $_.Suites -contains 'super' }); $odd = @($Reach | Where-Object { -not $_.Known }); $all = @($Reach | Where-Object { $_.Suites -contains 'all' })
    $tests = 'super'; $names = @($features | ForEach-Object { $_.name })
    $why = if ($Level -eq 'major') { 'a major release' }
           elseif ($Asked) { 'the owner asked for the super-suite' }
           elseif ($super.Count) { "$(@($super | ForEach-Object { if ($_.Why) { $_.Why } else { 'a path that needs every test' } } | Select-Object -Unique) -join '; ') changed: $(Format-Files $super)" }
           elseif ($Level -eq 'point') { $tests = 'point'; $names = @(); 'a point release runs no device tests' }
           else {
               $tests = 'core'
               if (-not $Reach.Count) { 'no changed file to choose by: every suite' }
               elseif ($odd.Count) { "every suite, for a path with no rule: $(Format-Files $odd)" }
               elseif ($all.Count) { "every suite, for what the whole app shares: $(Format-Files $all)" }
               else {
                   $names = @($names | Where-Object { $n = $_; @($Reach | Where-Object { $_.Suites -contains $n }).Count })
                   if ($names.Count) { "the core test, and the suites $(Format-Files @($Reach | Where-Object { $_.Suites.Count })) can reach" } else { 'the core test alone: no changed file calls for a suite' }
               }
           }
    $run = @($checks | Where-Object { $tests -eq 'super' -or ($tests -eq 'core' -and ($_.layer -eq 'core' -or $names -contains $_.name)) })
    $left = @($checks | Where-Object { $run -notcontains $_ } | ForEach-Object { if ($_.layer -eq 'core') { "$($_.name) (the core test)" } else { $_.name } })
    if (-not $core.Count) { $left += 'a core test (this project has none yet)' }
    $left += @($Reach | Where-Object { $_.ByHand } | ForEach-Object { "$($_.ByHand) (run by hand)" } | Select-Object -Unique)
    [pscustomobject]@{ Tests = $tests; Suites = $names; Run = @($run | ForEach-Object { $_.name }); Why = $why; NotTested = $left; NoRule = @($odd | ForEach-Object { $_.File }) }
}

# ---- the super-suite's record, and the owner's request for one ----

function Get-SuperAsked($Pipe) { Join-Path $Pipe.State 'super-asked' }
function Get-SuperLast($Pipe, [datetime]$Now = (Get-Date)) {
    $file = Join-Path $Pipe.State 'super-suite.json'
    if (-not (Test-Path $file)) { return 'the super-suite has not passed yet' }
    try { $r = Read-Json $file; $at = Get-Utc $r.at } catch { return "the record of the super-suite's last pass can't be read ($file)" }
    $days = [int][Math]::Floor(($Now.ToUniversalTime() - $at).TotalDays)
    "the super-suite last passed on v$($r.version), $(if ($days -lt 1) { 'today' } elseif ($days -eq 1) { 'yesterday' } else { "$days days ago" })"
}

# The choice as the lines of TESTS.txt.
function Format-Tests($t) {
    "tests: $($t.Tests)"
    "suites: $(if ($t.Suites.Count) { $t.Suites -join ', ' } else { 'none' })"
    "why: $($t.Why)"
    "NOT TESTED: $(if ($t.NotTested.Count) { $t.NotTested -join ', ' } else { 'nothing that has a test here' })"
    if ($t.NoRule.Count) { "NO RULE in .claude/pipeline.json for: $($t.NoRule -join ', ')" }
}
