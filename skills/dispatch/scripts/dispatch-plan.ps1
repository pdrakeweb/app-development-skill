# Sizes a request for the dispatch skill: which model, effort and compact window a new session should get, and what this
# project has that a dispatch can use. A small change then doesn't get the most expensive settings, nor a risky one the
# cheapest. Reads only: it writes nothing and starts nothing.
#
#   pwsh -NoProfile -File dispatch-plan.ps1 -Request "Make the splash page shorter" -Own <your model id>
#   pwsh -NoProfile -File dispatch-plan.ps1 -RequestFile request.txt -Project C:/src/app -Own <id> -OwnEffort high -Json
#
# Runs on Windows PowerShell 5.1 and PowerShell 7. Keep it ASCII: 5.1 misreads anything else.
#
# The rubric is plain keyword rules, kept here so it can be tested and changed in one place (tools/test-dispatch-plan.ps1
# in the skill's repository). It is a starting point: the session may overrule it, and then says so.
# A project adds its own areas and paths in .claude/dispatch.json (see SKILL.md, "What a project can supply").
param(
    [string]$Request, [string]$RequestFile,   # the person's words; use the file when they hold quotes, $ or backticks
    [string]$Project = '.',                   # the project's folder, or a parent folder of several
    [string]$Own, [string]$OwnEffort,         # the dispatching session's own model and effort
    [switch]$Discuss,                         # the person wants to talk it through first
    [switch]$Json
)

$Defaults = @{
    # One place for the models, by full ID, so that a newer model is a one-line change and its test.
    Models = @{ light = 'claude-haiku-5-5'; standard = 'claude-sonnet-5-6'; deep = 'claude-opus-5-6' }
    # What makes a change risky, on any app: things that lose data, leak it, cost money or hurt someone when wrong.
    Areas  = [ordered]@{
        'privacy or a named invariant'       = '\bprivacy\b|\bprivate\b|\bsensitive\b|\bunlock|\bINV-|\binvariants?\b'
        'security, keys or encryption'       = '\bsecurity\b|crypto|\b(en|de)crypt|\bsecrets?\b|credential|password|passcode|(?-i:\bPINs?\b)|\b(access|auth|api|refresh) tokens?\b|\bauth(entication|orization)?\b|\blog-?ins?\b|\bsign-?ins?\b|\bkeys?\b'
        'sync, pairing or a protocol'        = '\bsync|\bpair(ing|ed)?\b|\bprotocols?\b|\bwire format\b'
        'stored data, its format or upgrades' = '\bschemas?\b|\bmigrat|\bdatabases?\b|\bfile formats?\b|\bupgrades?\b|\bback(ing)? ?up|\brestor|\bdata loss\b|\bdelet\w* (all|every|the user|user|their)\b'
        'money'                              = '\bpayments?\b|\bbilling\b|\bpurchas|\bsubscriptions?\b|\brefunds?\b|\bcheckout\b'
        'people''s safety'                   = '\bsafety\b|\bemergency\b|\bmedical\b|\bdos(e|es|age)\b'
        'what an AI model is told'           = '\bprompts?\b|\bllm\b|\bAI\b|\bmodel''?s instructions\b'
        'signing, release or the build'      = '\bsigning\b|\bkeystore\b|\bcertificates?\b|\bmanifest\b|\bpermissions?\b|\brelease build\b|\bbuild (script|file|system|config)|\bshrink(er|ing)\b'
    }
    # Areas whose work loops: read back, revised and rerun many times, so it fills a context.
    Loops  = @('what an AI model is told')
}
# Words and looks only, however close to a protected area. The person naming the exact words is a text change.
$looks = '\btypos?\b|\b(re)?wording\b|\bshould (read|say)\b|\bto read\b|\bsay .{0,40}instead\b|\bcolou?rs?\b|\bspacing\b|\bpadding\b|\bfonts?\b|\bmargins?\b|\balign|\bborders?\b'
# Small as well, but only when nothing protected is named: "caption" and "rename" also turn up in data changes.
$small = "$looks|\bcopy\b|\brenam|\blabels?\b|\bicons?\b|\bshorter\b|\blonger\b|\blogo\b|\bsplash\b|\btext on\b|\btweak|\bpolish\b|\bdocs?\b|\breadme\b|\bcode comments?\b|\bstrings?\b|\bcaptions?\b|\btitles?\b|\bheadings?\b"
# New behaviour, whatever else the sentence says: "Add a title search" is not a change to a title.
$adds = '\b(add|build|implement|create|support|allow|let|encrypt|decrypt|migrate|store|sync|send)\b(?! (button|label|screen|page|icon|menu|title|heading))'
$big = '\bredesign|\brework|\brewrit|\boverhaul|\bnew flow\b|\bnew screens?\b|\b(all|every) screens?\b|\bacross the app\b|\bend.to.end\b|\bmigrat|\brefactor|\bseveral\b|\bmultiple\b|\band also\b'

$Efforts = 'low', 'medium', 'high', 'xhigh', 'max'
function Get-Rank([string]$Id) {   # which family a model ID belongs to; 0 when it can't be told
    $i = 0; foreach ($f in 'haiku', 'sonnet', 'opus', 'fable') { $i++; if ($Id -match $f) { return $i } }
    0
}

# The project's own settings over the defaults. A file that can't be read is an error, never "no settings".
function Get-DispatchConfig([string]$Root) {
    $c = @{ Models = $Defaults.Models.Clone(); Areas = [ordered]@{}; Loops = @($Defaults.Loops); Presets = @{}; State = $null; Base = $null; File = $null }
    foreach ($k in $Defaults.Areas.Keys) { $c.Areas[$k] = $Defaults.Areas[$k] }
    $f = if ($Root) { Join-Path $Root '.claude/dispatch.json' }
    if (-not $f -or -not (Test-Path -LiteralPath $f)) { return $c }
    try { $j = Get-Content -LiteralPath $f -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop } catch { throw "$f can't be read as JSON: $($_.Exception.Message)" }
    $c.File = $f
    $known = 'models', 'areas', 'loops', 'presets', 'state', 'base'
    foreach ($p in @($j.PSObject.Properties)) { if ($known -notcontains $p.Name) { throw "$f has an unknown key '$($p.Name)'. Known: $($known -join ', ')" } }
    if ($j.models) { foreach ($p in $j.models.PSObject.Properties) { if (-not $c.Models.ContainsKey($p.Name)) { throw "$f models: '$($p.Name)' is not light, standard or deep" }; $c.Models[$p.Name] = [string]$p.Value } }
    if ($j.areas) {
        foreach ($p in $j.areas.PSObject.Properties) {
            if (-not $p.Value) { $c.Areas.Remove($p.Name); continue }   # null turns a default area off
            try { [void][regex]::new([string]$p.Value) } catch { throw "$f areas: '$($p.Name)' is not a valid pattern" }
            $c.Areas[$p.Name] = [string]$p.Value
        }
    }
    if ($j.loops) { $c.Loops += @($j.loops) }
    if ($j.presets) { foreach ($p in $j.presets.PSObject.Properties) { $c.Presets[$p.Name] = [string]$p.Value } }
    $c.State = $j.state; $c.Base = $j.base
    $c
}

function Get-DispatchPlan([string]$Text, [string]$Own, [string]$OwnEffort, [bool]$Discuss = $false, $Config = (Get-DispatchConfig '')) {
    $reasons = @(); $score = 1   # 0 light, 1 standard, 2 deep
    $hits = @($Config.Areas.Keys | Where-Object { $Text -match $Config.Areas[$_] })
    $isBig = $Text -match $big
    # The new words themselves don't count: "should say Send instead of Share" sends nothing.
    $isNew = ($Text -replace '\b(should (read|say)|to read|say)\b[^.,;\r\n]{0,40}', '') -match $adds
    $isLooks = $Text -match $looks -and -not $isBig -and -not $isNew
    $isSmall = $Text -match $small -and -not $isBig -and -not $isNew
    $words = @($Text -split '\s+' | Where-Object { $_ }).Count
    if ($hits.Count) {
        $reasons += "touches $($hits -join '; ')"
        # How a protected screen looks is not what it protects, but the work is still next to it: never light.
        if ($isLooks -and $hits.Count -eq 1) { $reasons += 'wording or looks only' } else { $score = 2 }
    } elseif ($isSmall) { $reasons += 'wording or looks only'; $score = 0 }
    # Width alone raises the effort, not the model: a big layout job is long, not subtle.
    if ($isBig) { $reasons += 'wide or structural change' }
    if (-not $hits.Count -and $words -gt 80) { $reasons += 'long request: many parts'; $score = [Math]::Min(2, $score + 1) }
    if ($Discuss -and $score -eq 0) { $reasons += 'a discussion needs judgement'; $score = 1 }
    if (-not $reasons.Count) { $reasons += 'an ordinary feature change' }
    $tier = @('light', 'standard', 'deep')[$score]
    $effort = switch ($tier) {
        'light'    { if ($words -gt 25) { 'medium' } else { 'low' } }
        'standard' { if ($isBig -or $words -gt 60) { 'high' } else { 'medium' } }
        'deep'     { if ($hits.Count -ge 3 -or ($isBig -and $hits.Count)) { 'xhigh' } else { 'high' } }
    }
    $model = $Config.Models[$tier]
    # The auto-compact window. A compaction loses the session's place, but a bigger context costs more on every call, so
    # only long or looping deep work gets more than the project's own setting (null).
    $loops = @($hits | Where-Object { $Config.Loops -contains $_ }).Count -gt 0
    $compact = if ($tier -ne 'deep') { $null }
        elseif ($effort -eq 'xhigh' -and ($loops -or $words -gt 80)) { 1000000 }
        elseif ($effort -eq 'xhigh' -or $loops -or $isBig -or $words -gt 80) { 750000 }
        else { 500000 }
    # A session starts only its own model family or a cheaper one, at its own effort or lower. When the plan needs more,
    # the person decides (Capped): a quiet downgrade on the riskiest work is what the sizing exists to prevent.
    $capped = $false; $needs = $null; $want = Get-Rank $model; $have = Get-Rank $Own
    if ($want -and $want -gt $have -and ($have -or $tier -eq 'deep')) {
        $capped = $true; $needs = "$model at $effort effort"
        $reasons += $(if ($have) { "needs $model; this session can start $Own at most" } else { "needs $model, and this session's own model is not known" })
        if ($have) { $model = $Own } else { $model = $Config.Models['standard'] }
        $compact = $null   # a cheaper model's window isn't known to reach more
    }
    $lower = $OwnEffort -and $Efforts -contains $OwnEffort -and [array]::IndexOf($Efforts, $effort) -gt [array]::IndexOf($Efforts, $OwnEffort)
    if ($lower) {
        $reasons += "planned $effort effort; this session can start $OwnEffort at most"
        if ($tier -eq 'deep') { $capped = $true; if (-not $needs) { $needs = "$model at $effort effort" } }
        $effort = $OwnEffort
    }
    $preset = $null; if ($compact) { $preset = $Config.Presets["$compact"] }
    [pscustomobject]@{ Tier = $tier; Model = $model; Effort = $effort; Capped = $capped; Needs = $needs; Reasons = $reasons; Words = $words; CompactWindow = $compact; Preset = $preset }
}

# What the project has. Everything optional is null or false when it isn't there, and the skill then leaves out what
# depends on it.
function Get-DispatchProject([string]$Folder, [string]$Text) {
    $full = (Resolve-Path -LiteralPath $Folder -ErrorAction Stop).ProviderPath
    $r = [ordered]@{ Folder = $full; Git = $false; Commits = $false; Remote = $false; Base = $null; Work = $null; State = $null; WorkerRules = $false; Config = $null; Repos = @() }
    $hasGit = [bool](Get-Command git -ErrorAction SilentlyContinue)
    $top = if ($hasGit) { "$(git -C $full rev-parse --show-toplevel 2>$null)".Trim() }
    if (-not $top) {
        # A folder that holds several projects. Linked worktrees have a .git file, not a folder: they aren't projects.
        $kids = @(Get-ChildItem -LiteralPath $full -Directory -ErrorAction SilentlyContinue | Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName '.git') -PathType Container } | ForEach-Object { $_.Name })
        $named = @($kids | Where-Object { $Text -match "(?<![\w-])$([regex]::Escape($_))(?![\w-])" })
        $r.Repos = @(if ($named.Count) { $named } else { $kids })
        $root = $full; $main = $full
    } else {
        $r.Folder = $top; $r.Git = $true; $root = $top
        $r.Commits = [bool]"$(git -C $top rev-parse --verify -q HEAD 2>$null)"
        $r.Remote = [bool]"$(git -C $top remote 2>$null)"
        # Pipeline state is git-ignored, so it is in the main checkout only, not in a worktree.
        $common = "$(git -C $top rev-parse --path-format=absolute --git-common-dir 2>$null)".Trim()
        $main = if ($common -and (Split-Path $common -Leaf) -eq '.git') { Split-Path $common -Parent } else { $top }
        $base = "$(git -C $top symbolic-ref --short -q refs/remotes/origin/HEAD 2>$null)".Trim()
        if (-not $base) { $base = @('main', 'master' | Where-Object { "$(git -C $top rev-parse --verify -q "refs/heads/$_" 2>$null)" })[0] }
        $r.Base = $base
    }
    $cfg = Get-DispatchConfig $root
    $r.Config = $cfg.File
    if ($cfg.Base) { $r.Base = $cfg.Base }
    # The plugin's own pipeline, through the project's launcher; or a worker script the project keeps itself.
    if (Test-Path -LiteralPath (Join-Path $root '.claude/pipeline.json')) { $r.Work = 'pwsh -NoProfile -File .claude/pipeline.ps1 work' }
    elseif (Test-Path -LiteralPath (Join-Path $root '.claude/scripts/work.ps1')) { $r.Work = 'pwsh -NoProfile -File .claude/scripts/work.ps1' }
    $state = Join-Path $main $(if ($cfg.State) { $cfg.State } else { '.pipeline/state' })
    if ($cfg.State -or (Test-Path -LiteralPath $state)) { $r.State = $state }
    $md = Join-Path $root 'CLAUDE.md'
    if (Test-Path -LiteralPath $md) { $r.WorkerRules = [bool](Select-String -LiteralPath $md -Pattern 'Feature Worker' -Quiet) }
    @{ Project = [pscustomobject]$r; Config = $cfg }
}

# Minutes until the branch is queued, from what work really took (estimates.csv: one row per queued branch). Dispatches of
# the same tier once 5 of them have an actual time (joined by branch, dispatches.csv), otherwise the last 40 branches.
function Get-ExpectedMinutes([string]$Tier, [string]$State) {
    $est = Join-Path $State 'estimates.csv'; $log = Join-Path $State 'dispatches.csv'
    if (-not (Test-Path -LiteralPath $est)) { return $null }
    $rows = @(Import-Csv -LiteralPath $est | Where-Object { $_.actual -match '^\d+(\.\d+)?$' }); $basis = 'the last 40 branches'
    if (Test-Path -LiteralPath $log) {
        $mine = @(Import-Csv -LiteralPath $log | Where-Object { $_.tier -eq $Tier -and $_.branch } | ForEach-Object { $_.branch })
        $same = @($rows | Where-Object { $mine -contains $_.branch })
        if ($same.Count -ge 5) { $rows = $same; $basis = "$($same.Count) earlier $Tier dispatches" }
    }
    $mins = @($rows | Select-Object -Last 40 | ForEach-Object { [double]$_.actual } | Sort-Object)
    if (-not $mins.Count) { return $null }
    [pscustomobject]@{ Median = [int][Math]::Round($mins[[int][Math]::Floor(($mins.Count - 1) / 2.0 + 0.5)]); Basis = $basis }
}

# How long a release run takes once a branch is queued: the median of the last 20 (run-times.csv).
function Get-ReleaseMinutes([string]$State) {
    $f = Join-Path $State 'run-times.csv'
    if (-not (Test-Path -LiteralPath $f)) { return $null }
    $m = @(Import-Csv -LiteralPath $f | Where-Object { $_.kind -eq 'release' } | Select-Object -Last 20 | ForEach-Object { [double]$_.minutes } | Sort-Object)
    if ($m.Count) { [int][Math]::Round($m[[int][Math]::Floor(($m.Count - 1) / 2.0)]) }
}

# The release a branch queued now would most likely be in: the next point version after the newest v* tag.
function Get-NextRelease([string]$Root) {
    $tags = @(git -C $Root tag -l 'v*' 2>$null | Where-Object { $_ -match '^v\d+\.\d+\.\d+$' })
    if (-not $tags.Count) { return $null }
    $v = $tags | ForEach-Object { [version]$_.Substring(1) } | Sort-Object | Select-Object -Last 1
    "$($v.Major).$($v.Minor).$($v.Build + 1)"
}

function Get-Dispatch([string]$Text, [string]$Folder, [string]$Own, [string]$OwnEffort, [bool]$Discuss) {
    $found = Get-DispatchProject $Folder $Text; $proj = $found.Project
    $p = Get-DispatchPlan $Text $Own $OwnEffort $Discuss $found.Config
    # A time and a release number only where a pipeline has recorded them. Never a guess, and none for a discussion.
    $eta = $null; $next = $null; $basis = $null
    if ($proj.State -and -not $Discuss) {
        $e = Get-ExpectedMinutes $p.Tier $proj.State; $run = Get-ReleaseMinutes $proj.State
        if ($e) { $eta = $e.Median + [int]$run; $basis = $e.Basis }
        if ($null -ne $run) { $next = Get-NextRelease $proj.Folder }
    }
    $p | Add-Member EtaMinutes $eta; $p | Add-Member EtaBasis $basis; $p | Add-Member NextRelease $next; $p | Add-Member Project $proj
    $p
}

if ($MyInvocation.InvocationName -ne '.') {
    try {
        if ($RequestFile) { $Request = Get-Content -LiteralPath $RequestFile -Raw -Encoding UTF8 -ErrorAction Stop }
        if (-not "$Request".Trim()) { throw 'Give the request: -Request "<words>" or -RequestFile <path>' }
        $p = Get-Dispatch $Request $Project $Own $OwnEffort ([bool]$Discuss)
    } catch { [Console]::Error.WriteLine("dispatch-plan: $($_.Exception.Message)"); exit 1 }
    if ($Json) { $p | ConvertTo-Json -Depth 4 -Compress; exit 0 }
    "Tier:    $($p.Tier)"; "Model:   $($p.Model)"; "Effort:  $($p.Effort)"; "Why:     $($p.Reasons -join '; ')"
    if ($p.Capped) { "Capped:  needs $($p.Needs). Ask before starting." }
    if ($p.CompactWindow) { "Compact: $($p.CompactWindow)$(if ($p.Preset) { " (environment '$($p.Preset)')" })" }
    if ($p.EtaMinutes) { "ETA:     about $($p.EtaMinutes) minutes$(if ($p.NextRelease) { ", release $($p.NextRelease)" }) (from $($p.EtaBasis))" }
    "Project: $($p.Project.Folder)$(if (-not $p.Project.Git) { ' (not a git repository)' })"
    if ($p.Project.Repos.Count) { "Repos:   $($p.Project.Repos -join ', ')" }
}
