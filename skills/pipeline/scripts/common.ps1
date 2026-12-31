# What every pipeline script shares: which project this is, its settings, and where its files are. Dot-source it, then
# call Get-Pipeline. Functions only. PowerShell 7.
#
# A project keeps two files: .claude/pipeline.json (its settings, committed) and .claude/pipeline.ps1 (the launcher that
# finds these scripts). Everything the pipeline writes goes in .pipeline/ of the main checkout, which git ignores:
# outside .claude/, because Claude Code refuses headless writes there. .pipeline/local.json holds what is private to this
# computer (Drive folder ids, a token file somewhere else) and wins over the committed settings.

function Read-Json([string]$File) { Get-Content -LiteralPath $File -Raw | ConvertFrom-Json -AsHashtable -DateKind String }

# $Over wins; tables merge key by key, anything else (lists too) is replaced whole.
function Merge-Settings($Under, $Over) {
    $m = @{}; foreach ($k in $Under.Keys) { $m[$k] = $Under[$k] }
    foreach ($k in $Over.Keys) {
        $m[$k] = if ($m[$k] -is [Collections.IDictionary] -and $Over[$k] -is [Collections.IDictionary]) { Merge-Settings $m[$k] $Over[$k] } else { $Over[$k] }
    }
    $m
}

# Everything a project can set, with what it gets when it doesn't. Releases, uploads, pre-releases and starting at
# sign-in are off until the project turns them on.
function Get-DefaultSettings {
    @{
        name = ''; id = ''; trunk = 'main'; remote = 'origin'; kit = ''
        parts = @('worker')                       # worker, integrate, watcher
        test = ''                                 # the whole test suite, as one command
        worktrees = @{ dir = '.claude/worktrees'; copy = @(); ignored = @() }
        guards = @()                              # @{ path; why }: a file there stops every run (a paid test waiting, for one)
        trailers = @()                            # @{ paths; trailer; why; pass; owed }: a change there needs that line in a commit message
        protected = @()                           # path patterns whose conflicts are never resolved by the coordinator
        version = @{ file = ''; pattern = ''; code = '' }
        suite = @{ checks = @(); rules = @() }
        levels = @{ major = @(); minor = @(); screens = ''; screensFrom = 2; lines = 1200; files = 40; cadence = 10 }
        release = @{ enabled = $false; artifacts = @() }
        prerelease = @{ enabled = $false; build = ''; artifact = ''; as = ''; refuse = ''; check = '' }
        watcher = @{ poll = 60; attempts = 2; busyAt = 85; roomGb = 0; fixers = 2; autostart = $false; remoteControl = $false; capacity = 6; tick = ''; saveFactor = 2.0; settle = 0; runMinutes = 360
                     tools = 'Bash,Edit,Read,Write,Glob,Grep'; messenger = 'haiku'; claude = '' }
        board = @{ port = 8791; desktop = $false }
        drive = @{ enabled = $false; builds = ''; older = ''; scope = 'file'; label = 'Google Drive' }
        tokenFile = ''
    }
}

# The main checkout of the project $From is in: worktrees share its state.
function Get-PipelineRoot([string]$From = (Get-Location).Path) {
    $common = "$(git -C $From rev-parse --path-format=absolute --git-common-dir 2>$null)".Trim()
    if (-not $common) { throw "$From is not in a git repository." }
    ([IO.Path]::GetFullPath((Split-Path $common -Parent)))
}

function Get-ShortHash([string]$Text) {
    $h = [Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($Text))
    ([BitConverter]::ToString($h) -replace '-').Substring(0, 8).ToLowerInvariant()
}

# What's wrong with a project's settings, as sentences; nothing when they're fine. Loud beats a run that quietly does less.
function Test-Settings($S) {
    $known = Get-DefaultSettings
    foreach ($k in $S.Keys) { if (-not $known.ContainsKey($k) -and $k -notin '$schema', 'comment', 'home') { "'$k' is not a setting" } }
    foreach ($t in @($known.Keys | Where-Object { $known[$_] -is [Collections.IDictionary] })) {
        if ($S[$t] -isnot [Collections.IDictionary]) { "'$t' must be a table"; continue }
        foreach ($k in $S[$t].Keys) { if (-not $known[$t].ContainsKey($k) -and $k -ne 'comment') { "'$t.$k' is not a setting" } }
    }
    foreach ($p in @($S.parts)) { if ($p -notin 'worker', 'integrate', 'watcher') { "part '$p' is not worker, integrate or watcher" } }
    if (@($S.parts) -contains 'watcher' -and @($S.parts) -notcontains 'integrate') { "the watcher needs the integrate part" }
    $names = @()
    $layerOf = @{}; foreach ($c in @($S.suite.checks)) { if ($c.name) { $layerOf["$($c.name)"] = "$($c.layer)" } }
    foreach ($c in @($S.suite.checks)) {
        if (-not $c.name -or (-not $c.run -and -not $c.in)) { "every suite check needs a name and a run command"; continue }
        foreach ($k in $c.Keys) { if ($k -notin 'name', 'run', 'on', 'layer', 'in', 'infra', 'minutes', 'priority', 'always', 'comment') { "check '$($c.name)': '$k' is not a setting" } }
        if ($c.priority -and $c.priority -ne 'idle') { "check '$($c.name)': priority is idle, or left out" }
        if ($c.layer -and $c.layer -notin 'core', 'feature', 'super') { "check '$($c.name)': layer is core, feature or super" }
        if ($c.layer -and ($c.on -or $c.always)) { "check '$($c.name)': one with a layer is for releases, and runs by its layer: no 'on' or 'always'" }
        if ($c.name -in 'all', 'super') { "check '$($c.name)': that name means something else in a rule's suites" }
        if ($c.in -and ($c.run -or $c.layer -ne 'feature' -or $layerOf["$($c.in)"] -ne 'core')) { "check '$($c.name)': 'in' is for a feature suite with no run of its own, and names a core check" }
        if ($c.name -notmatch '^[a-z0-9][a-z0-9-]*$') { "check '$($c.name)': use small letters, digits and hyphens" }
        if ($c.on -and $c.on -notin 'release', 'merge') { "check '$($c.name)': on is release or merge" }
        $names += $c.name
    }
    foreach ($r in @($S.suite.rules)) {
        if (-not $r.match) { 'every suite rule needs a match pattern'; continue }
        try { $null = [regex]$r.match } catch { "suite rule '$($r.match)' is not a valid pattern" }
        foreach ($k in $r.Keys) { if ($k -notin 'match', 'checks', 'suites', 'app', 'why', 'byHand', 'comment') { "suite rule '$($r.match)': '$k' is not a setting" } }
        foreach ($c in @($r.checks)) {
            if ($c -and $names -notcontains $c) { "suite rule '$($r.match)' names a check that isn't there: $c" }
            elseif ($c -and $layerOf[$c]) { "suite rule '$($r.match)': $c has a layer, so it goes by suites, not checks" }
        }
        foreach ($c in @($r.suites)) { if ($c -and $c -notin 'all', 'super' -and $layerOf[$c] -ne 'feature') { "suite rule '$($r.match)' names a feature suite that isn't there: $c" } }
        # Said, not guessed: a rule that forgot would skip suites without a word.
        if ($r.app -and -not $r.ContainsKey('suites') -and $layerOf.Values -contains 'feature') { "suite rule '$($r.match)' must say its suites ([] for the core test alone)" }
    }
    if ($S.version.file -and "$($S.version.pattern)" -notmatch '\{version\}') { 'version.pattern must hold {version}' }
    if ($S.version.code -and $S.version.code -notmatch '\{code\}') { 'version.code must hold {code}' }
    if (-not ($S.watcher.runMinutes -as [double] -gt 0)) { 'watcher.runMinutes must be a number of minutes above 0' }
    if ($S.drive.scope -notin 'file', 'full') { 'drive.scope is file or full' }
    if ([int]$S.board.port -lt 1024 -or [int]$S.board.port -gt 65535) { 'board.port must be 1024 to 65535' }
}

# This project's names, paths and settings. Two projects on one computer never share a lock, a port, a task or a file: the
# lock and task names carry a hash of the project's folder, so even two copies of one repository are apart.
function Get-Pipeline([string]$From = (Get-Location).Path) {
    $root = Get-PipelineRoot $From
    $file = Join-Path $root '.claude/pipeline.json'; $local = Join-Path $root '.pipeline/local.json'
    if (-not (Test-Path -LiteralPath $file)) { throw "This project has no .claude/pipeline.json. Set the pipeline up first (the plugin's pipeline command)." }
    $s = Get-DefaultSettings
    foreach ($f in $file, $local) {
        if (Test-Path -LiteralPath $f) { try { $s = Merge-Settings $s (Read-Json $f) } catch { throw "Can't read ${f}: $($_.Exception.Message)" } }
    }
    $bad = @(Test-Settings $s); if ($bad.Count) { throw "Fix .claude/pipeline.json: $($bad -join '; ')." }
    $name = if ($s.name) { $s.name } else { Split-Path $root -Leaf }
    $id = if ($s.id) { $s.id } else { ($name.ToLowerInvariant() -replace '[^a-z0-9]+', '-').Trim('-') }
    $key = "$id-$(Get-ShortHash $root.ToLowerInvariant())"
    $dir = Join-Path $root '.pipeline'
    [pscustomobject]@{
        Name = $name; Id = $id; Key = $key; Root = $root; Dir = $dir; Settings = $s; Home = $PSScriptRoot
        Trunk = $s.trunk; Remote = $s.remote; Main = "$($s.remote)/$($s.trunk)"
        Logs = Join-Path $dir 'logs'; State = Join-Path $dir 'state'; Work = Join-Path $dir 'work'; Releases = Join-Path $dir 'releases'
        Lock = Join-Path $dir 'integrate.lock'; History = Join-Path $dir 'logs/integration-history.md'
        WatcherMutex = "Local\AppPipeline-watch-$key"; RemoteMutex = "Local\AppPipeline-remote-$key"
        TaskFolder = '\App pipeline\'; WatcherTask = "$name release watcher ($key)"; RemoteTask = "$name remote control ($key)"
        Tag = "[$name release watcher]"
        TokenFile = if ($s.tokenFile) { $s.tokenFile } else { Join-Path $HOME '.app-pipeline/claude-watcher-token.dpapi' }
        Launcher = Join-Path $root '.claude/pipeline.ps1'
    }
}

function New-PipelineFolders($Pipe) { New-Item -ItemType Directory -Force $Pipe.Logs, $Pipe.State, $Pipe.Work | Out-Null }

# The kit's folder: files a platform skill brings for its kind of app, in its own pipeline/ folder. '' when there is none.
function Get-KitFolder($Pipe) {
    if (-not $Pipe.Settings.kit) { return '' }
    $k = $Pipe.Settings.kit
    if ([IO.Path]::IsPathRooted($k)) { if (Test-Path $k) { return $k }; throw "The kit folder $k isn't there." }
    $near = Join-Path $Pipe.Home "../../$k/pipeline"
    if (Test-Path $near) { return [IO.Path]::GetFullPath($near) }
    $record = Join-Path $(if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { Join-Path $HOME '.claude' }) 'plugins/installed_plugins.json'
    if (Test-Path $record) {
        foreach ($e in @((Read-Json $record).plugins.Values | ForEach-Object { $_ } | Sort-Object { "$($_.lastUpdated)" } -Descending)) {
            $d = Join-Path "$($e.installPath)" "skills/$k/pipeline"; if ($e.installPath -and (Test-Path $d)) { return $d }
        }
    }
    throw "This project's kit '$k' isn't installed: no plugin here has skills/$k/pipeline."
}
function Expand-Command($Pipe, [string]$Command) { if ($Command -match '\{kit\}') { $Command.Replace('{kit}', (Get-KitFolder $Pipe)) } else { $Command } }

# ---- versions ----

# $ at the end also fits a Windows line ending, where .NET would only stop before the line feed.
function Get-LineEnd([string]$Pattern) { $Pattern -replace '(?<!\\)\$$', '(?=\r?$)' }
function Get-VersionPattern([string]$Pattern) { [regex]('(?m)' + (Get-LineEnd $Pattern).Replace('{version}', '(?<version>\d+\.\d+\.\d+)')) }
function Get-CodePattern([string]$Pattern) { [regex]('(?m)' + (Get-LineEnd $Pattern).Replace('{code}', '(?<code>\d+)')) }
# The highest vX.Y.Z tag at a commit or before it. Others (v2.1, v2.4.0-beta.1) are nobody's release here.
function Get-LatestTag($Pipe, [string]$At = $Pipe.Main) {
    "$(@(git -C $Pipe.Root tag --merged $At --list 'v*' 2>$null) -match '^v\d+\.\d+\.\d+$' | Sort-Object { [version]$_.Substring(1) } | Select-Object -Last 1)"
}
# Why the tags can't say what the next version is, or nothing. Starting again at 0.0.1 beside v2.1 would be worse than a stop.
function Get-TagTrouble($Pipe, [string]$At = $Pipe.Main) {
    if ($Pipe.Settings.version.file -or (Get-LatestTag $Pipe $At)) { return }
    $odd = @(@(git -C $Pipe.Root tag --merged $At --list 'v*' 2>$null) -match '^v\d')
    if ($odd.Count) { "no tag says which version is the latest: $($odd[-1]) isn't vX.Y.Z. Tag the last release that way (v2.1.0, for v2.1) and push the tag" }
}

# The version at a commit: from the version file, or the latest tag when the project keeps no version in a file.
function Get-VersionAt($Pipe, [string]$At) {
    $v = $Pipe.Settings.version
    if (-not $v.file) { $t = Get-LatestTag $Pipe $At; if ($t -match '^v(\d+\.\d+\.\d+)$') { return $Matches[1] }; return '0.0.0' }
    $m = (Get-VersionPattern $v.pattern).Match(((git -C $Pipe.Root show "${At}:$($v.file)" 2>$null) -join "`n"))
    if ($m.Success) { $m.Groups['version'].Value }
}
function Step-Version([string]$Version, [string]$Level = 'point') {
    $x, $y, $z = $Version -split '\.' | ForEach-Object { [int]$_ }
    switch ($Level) { 'major' { "$($x + 1).0.0" } 'minor' { "$x.$($y + 1).0" } default { "$x.$y.$($z + 1)" } }
}
# The next version nobody has tagged: one tagged on another branch or computer can't be used again.
function Get-FreeVersion($Pipe, [string]$Version, [string]$Level = 'point') {
    do { $Version = Step-Version $Version $Level } while (git -C $Pipe.Root tag --list "v$Version")
    $Version
}

# ---- small things ----

# A branch name goes into a command line and a prompt. Git allows quotes, $ and ; in one: those are never run.
function Test-BranchName([string]$Name) { $Name -cmatch '^[A-Za-z0-9][A-Za-z0-9._/+-]*$' }
# Paths from git, as they are: git quotes the ones that aren't plain ASCII, and PowerShell reads git in the console's own encoding.
function Get-GitPaths([string[]]$Arguments) {
    $was = [Console]::OutputEncoding
    try { [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false) } catch { }
    try { $out = @(git -c core.quotepath=false @Arguments); $code = $LASTEXITCODE } finally { try { [Console]::OutputEncoding = $was } catch { } }
    if ($code -ne 0) { throw "git $($Arguments -join ' ') failed" }
    $out | Where-Object { $_ }
}
# What a worktree holds that git ignores and nobody can make again: a .env, for one. Removing the worktree would delete it
# without a word. What can: the pipeline's own logs, common build output, what the project lists itself (worktrees.ignored), and a
# file it copies into each worktree (worktrees.copy) while that is still the same as the main checkout's. One the worker changed isn't.
function Get-OddIgnored($Pipe, [string]$Worktree) {
    $fine = @(
        '^\.pipeline/$', '^\.gradle/$', '^\.kotlin/$', '^(.+/)?(build|dist|target|bin|obj|node_modules|coverage)/$', '^(.+/)?(__pycache__|\.pytest_cache|\.venv)/$', '^(.+/)?.+\.pyc$'
    ) + @($Pipe.Settings.worktrees.ignored | Where-Object { $_ })
    $copied = @($Pipe.Settings.worktrees.copy | Where-Object { $_ } | ForEach-Object { ($_ -replace '\\', '/').TrimEnd('/') })
    Get-GitPaths @('-C', $Worktree, 'status', '--porcelain', '--ignored') | Where-Object { $_ -like '!! *' } | ForEach-Object { $_.Substring(3).Trim('"') } |
        Where-Object { $e = $_; -not ($fine | Where-Object { $e -match $_ }) } |
        Where-Object { $copied -notcontains $_.TrimEnd('/') -or -not (Test-SameCopy (Join-Path $Worktree $_) (Join-Path $Pipe.Root $_)) }
}
# Whether a file, or every file in a folder, is in the other place too with the same content.
function Test-SameCopy([string]$Here, [string]$There) {
    if (Test-Path -LiteralPath $Here -PathType Leaf) { return (Test-Path -LiteralPath $There -PathType Leaf) -and (Get-FileHash -LiteralPath $Here).Hash -eq (Get-FileHash -LiteralPath $There).Hash }
    $top = (Get-Item -LiteralPath $Here -Force).FullName.TrimEnd('\', '/')
    foreach ($f in Get-ChildItem -LiteralPath $Here -Recurse -File -Force) { if (-not (Test-SameCopy $f.FullName (Join-Path $There $f.FullName.Substring($top.Length + 1)))) { return $false } }
    $true
}
function Get-SafeName([string]$Text) { $Text -replace '[^A-Za-z0-9._-]', '-' }
function Get-NormalPath([string]$Path) { ($Path -replace '/', '\').TrimEnd('\').ToLowerInvariant() }
function Get-Utc([string]$Iso) { [datetimeoffset]::Parse($Iso, [cultureinfo]::InvariantCulture).UtcDateTime }
function Read-Map([string]$File) { if (Test-Path -LiteralPath $File) { $m = Read-Json $File }; if ($m) { $m } else { @{} } }
# Moved into place, so a reader never sees half a file.
function Save-Json([string]$File, $Value) { $tmp = "$File.tmp"; $Value | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $tmp -Encoding utf8; Move-Item -LiteralPath $tmp $File -Force }
function Open-Lock($Pipe) { try { [IO.File]::Open($Pipe.Lock, 'OpenOrCreate', 'ReadWrite', 'None') } catch { $null } }

# The process a note in .pipeline/state names, only if it's still that one: ids are used again.
function Get-Noted($Note) {
    if (-not $Note.pid) { return }
    $found = Get-Process -Id ([int]$Note.pid) -ErrorAction SilentlyContinue
    if ($found -and [Math]::Abs(($found.StartTime.ToUniversalTime() - (Get-Utc $Note.started)).TotalSeconds) -lt 2) { $found }
}
# Starts a task's program so that exactly one runs afterwards, and says which. A task starts nothing while it still runs, and a
# second watcher ends at once while the first is alive; the program and its task end some seconds apart, in either order. So: wait
# until both are gone, start, then look for the new process. $State gives the task's state, $Process the live process or nothing.
function Start-Once([scriptblock]$State, [scriptblock]$Process, [scriptblock]$Start, [int]$Seconds = 60) {
    $until = (Get-Date).AddSeconds($Seconds)
    while ($true) {
        $p = & $Process; $busy = "$(& $State)" -eq 'Running'
        if ($p -and $busy) { return @{ Ok = $true; Text = "already running (pid $($p.Id)); to restart it, stop it first" } }
        if (-not $p -and -not $busy) { break }
        if ((Get-Date) -gt $until) { return @{ Ok = $false; Text = $(if ($p) { "NOT STARTED: one that this task didn't start still runs (pid $($p.Id)). Stop it first" } else { 'NOT STARTED: its task still runs, but nothing is at work in it' }) } }
        Start-Sleep -Milliseconds 500
    }
    & $Start; $until = (Get-Date).AddSeconds($Seconds)
    while (-not ($p = & $Process)) { if ((Get-Date) -gt $until) { return @{ Ok = $false; Text = "NOT RUNNING $Seconds seconds after its start" } }; Start-Sleep -Milliseconds 500 }
    @{ Ok = $true; Text = "started (pid $($p.Id))" }
}

# Whether an integration is running, in words, or nothing. The watcher holds the lock open during one. A run by hand can't.
function Get-Integration($Pipe) {
    if (Test-Path -LiteralPath $Pipe.Lock) { $l = Open-Lock $Pipe; if ($l) { $l.Dispose() } else { return 'an integration is running' } }
    Get-HandRun $Pipe
}
# The half about a run by hand, which is known by its log folder: it makes that before it looks at the lock, and the watcher takes the
# lock before it looks for the folder, so whichever starts second sees the first. A run is over once its folder has ENDED in it. One
# that forgot is over after 10 quiet minutes, unless its checks still run: they can be quiet for much longer. The watcher notes when
# a run of its own is over (run-ended), since one that crashed wrote no ENDED. $Own is the asker's own folder.
function Get-HandRun($Pipe, [string]$Own) {
    $from = (Get-Date).ToUniversalTime().AddDays(-1).ToString('yyyyMMddTHHmmssZ'); $mine = if ($Own) { Split-Path $Own -Leaf }
    $open = @(Get-ChildItem $Pipe.Logs -Directory -Filter 'integrate-*' -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -ne $mine -and $_.Name.Substring(10) -ge $from -and -not (Test-Path (Join-Path $_.FullName 'ENDED')) })
    if (-not $open.Count) { return }
    $checks = if ($IsWindows) { @(Get-CimInstance Win32_Process -Filter "Name='pwsh.exe'" -ErrorAction SilentlyContinue | ForEach-Object { "$($_.CommandLine)" }) -match '\s"?suite"?\s|integration-suite\.ps1' }
    $f = Join-Path $Pipe.State 'run-ended'; $ended = if (Test-Path $f) { (Get-Item $f).LastWriteTime } else { [datetime]::MinValue }
    foreach ($d in $open) {
        if (@($checks) -match [regex]::Escape($d.Name)) { return "an integration's checks still run ($($d.Name))" }
        $last = @($d) + @(Get-ChildItem $d.FullName -Recurse -File -ErrorAction SilentlyContinue) | Sort-Object LastWriteTime | Select-Object -Last 1
        if ($last.LastWriteTime -gt (Get-Date).AddMinutes(-10) -and $last.LastWriteTime -gt $ended) { return "someone integrates by hand ($($d.Name) was written to in the last 10 minutes)" }
    }
}

# Files where there must be none, by the project's own guards. Returns why nothing may run, or nothing.
function Get-GuardReason($Pipe, [string]$Top = $Pipe.Root) {
    foreach ($g in @($Pipe.Settings.guards)) {
        $d = Join-Path $Top $g.path
        if ((Test-Path $d) -and (Get-ChildItem $d -File -ErrorAction SilentlyContinue)) { return "$($g.path) holds a file ($($g.why))" }
    }
}

# The conditions for an integration, checked for free. Returns why the repository isn't ready, or nothing.
function Get-NotReadyReason($Pipe) {
    $ErrorActionPreference = 'Continue'
    $branch = "$(git -C $Pipe.Root branch --show-current)".Trim()
    if ($branch -ne $Pipe.Trunk) { return "the main checkout is on '$branch', not $($Pipe.Trunk)" }
    $dirty = @(git -C $Pipe.Root status --porcelain --untracked-files=no)
    if ($dirty.Count) { return "uncommitted changes to tracked files on $($Pipe.Trunk): $(($dirty | ForEach-Object { $_.Substring(3) }) -join ', ')" }
    # The coordinator pushes the trunk, so whatever is on it goes out: someone's own commit, or a merge a crashed run never tested.
    $ahead = @(git -C $Pipe.Root log --format=%s "refs/remotes/$($Pipe.Main)..refs/heads/$($Pipe.Trunk)" 2>$null)
    if ($LASTEXITCODE -ne 0) { return "$($Pipe.Main) isn't here yet: git fetch $($Pipe.Remote)" }
    if ($ahead.Count) { return "$($ahead.Count) commit$(if ($ahead.Count -gt 1) { 's' }) on $($Pipe.Trunk) $(if ($ahead.Count -gt 1) { "aren't" } else { "isn't" }) on $($Pipe.Main) ('$($ahead[0])'$(if ($ahead.Count -gt 1) { ' the newest' })). Push, or take them off $($Pipe.Trunk)" }
    if ($Pipe.Settings.release.enabled) { $t = Get-TagTrouble $Pipe; if ($t) { return $t } }
    Get-GuardReason $Pipe
}

# Where Claude Code notes its running sessions, one <pid>.json each.
function Get-SessionsFolder { Join-Path $(if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { Join-Path $HOME '.claude' }) 'sessions' }
# Nothing on an account without a desktop (a service's).
function Get-DesktopShortcut($Pipe) { $d = [Environment]::GetFolderPath('Desktop'); if ($d) { Join-Path $d "$($Pipe.Name) release dashboard.url" } }
