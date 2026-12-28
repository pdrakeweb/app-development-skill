# Removes the worktrees of finished sessions: archived, quiet for a day, merged, clean. Run by the coordinator, by hand,
# because only the Claude desktop app knows which sessions are archived (a headless run can't ask). Never forces
# anything.
#
#   1. In the coordinator session: list_sessions with include_archived, saved as JSON (an array of rows with
#      sessionId, title, cwd, isArchived, live, lastActivityAt).
#   2. reap-worktrees -SessionsFile <that file>            (dry run: says what it would do)
#      reap-worktrees -SessionsFile <that file> -Remove    (does it)
#
# A worktree in the project's worktrees folder goes only when ALL of these hold; otherwise it is skipped, with the reason:
#   - at least one session is recorded in it, every one is archived and none is live, and no Claude process has it as cwd
#   - the newest of those sessions was last active at least -MinHours ago (24: an archived session can be restored)
#   - its HEAD is already in the trunk, and `git status` shows no change and no untracked file
#   - the only ignored files are ones that can be made again: common build output, the files the project copies into each
#     worktree (worktrees.copy) and what it lists itself (worktrees.ignored). Anything else is skipped.
# Left alone always: bridge-* (the Remote Control server owns them). A branch checked out there goes with it, with
# `git branch -d`, so only if it is already in the trunk.
# Runs only when no integration is running: it holds the integration lock while it removes.
param(
    [Parameter(Mandatory)] [string]$SessionsFile,
    [double]$MinHours = 24,
    [switch]$Remove
)
$ErrorActionPreference = 'Continue'
. (Join-Path $PSScriptRoot 'common.ps1')
$Pipe = Get-Pipeline; New-PipelineFolders $Pipe
$root = $Pipe.Root; $trunk = $Pipe.Trunk
$logFile = Join-Path $Pipe.Logs 'worktree-reaper.log'
$norm = { param($x) Get-NormalPath $x }
function Say([string]$m) { Write-Output $m }
function Log([string]$m) { Say $m; Add-Content -Path $logFile -Value "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') $m" }

$allowedIgnored = @(
    '^\.gradle/$', '^\.kotlin/$', '^(.+/)?(build|dist|target|bin|obj|node_modules|coverage)/$', '^(.+/)?(__pycache__|\.pytest_cache|\.venv)/$', '^(.+/)?.+\.pyc$'
) + @($Pipe.Settings.worktrees.copy | Where-Object { $_ } | ForEach-Object { '^' + [regex]::Escape($_) + '$' }) + @($Pipe.Settings.worktrees.ignored | Where-Object { $_ })

$lock = $null
if ($Remove) {
    $lock = Open-Lock $Pipe
    if (-not $lock) { Say 'An integration is running: not removing anything now.'; exit 0 }
}
try {
    $sessions = @(Get-Content $SessionsFile -Raw | ConvertFrom-Json)
    $now = Get-Date

    $wts = @(); $cur = $null
    foreach ($l in (git worktree list --porcelain)) {
        if ($l -like 'worktree *') { $cur = @{ Path = $l.Substring(9); Branch = $null; Head = $null }; $wts += $cur }
        elseif ($l -like 'HEAD *') { $cur.Head = $l.Substring(5) }
        elseif ($l -like 'branch refs/heads/*') { $cur.Branch = $l.Substring(18) }
    }
    $base = & $norm (Join-Path $root $Pipe.Settings.worktrees.dir)
    $reaped = 0
    foreach ($w in $wts) {
        $p = & $norm $w.Path
        if (-not $p.StartsWith("$base\")) { continue }
        $name = Split-Path $w.Path -Leaf
        if ($name -like 'bridge-*') { continue }   # the Remote Control server's
        $skip = { param($why) Say "skip   $name`: $why" }

        $mine = @($sessions | Where-Object { $_.cwd -and (& $norm $_.cwd) -eq $p })
        if (-not $mine.Count) { & $skip 'no session is recorded in it, so nothing says it is finished'; continue }
        $open = @($mine | Where-Object { -not $_.isArchived -or $_.live })
        if ($open.Count) { & $skip "session '$($open[0].title)' is not archived or is still open"; continue }
        $busy = $false
        foreach ($f in (Get-ChildItem (Get-SessionsFolder) -Filter *.json -ErrorAction SilentlyContinue)) {
            try { $s = Get-Content $f.FullName -Raw | ConvertFrom-Json } catch { continue }
            $c = if ($s.cwd) { & $norm $s.cwd } else { '' }
            if ($c -and ($c -eq $p -or $c.StartsWith("$p\")) -and (Get-Process -Id ([int]$f.BaseName) -ErrorAction SilentlyContinue)) { $busy = $true }
        }
        if ($busy) { & $skip 'a Claude process has it as its working directory'; continue }
        $last = ($mine | ForEach-Object { [datetime]$_.lastActivityAt } | Measure-Object -Maximum).Maximum
        $hours = ($now.ToUniversalTime() - $last.ToUniversalTime()).TotalHours
        if ($hours -lt $MinHours) { & $skip ("its newest session was active {0:N1} h ago (needs {1:N0})" -f $hours, $MinHours); continue }

        git -C $root merge-base --is-ancestor $w.Head $trunk
        if ($LASTEXITCODE -ne 0) { & $skip "HEAD $($w.Head.Substring(0,7)) is not in $trunk yet"; continue }
        $status = @(git -C $w.Path status --porcelain --ignored)
        $dirty = @($status | Where-Object { $_ -notlike '!! *' })
        if ($dirty.Count) { & $skip "it has changes or untracked files ($($dirty[0].Trim()))"; continue }
        $odd = @($status | ForEach-Object { $_.Substring(3).Trim('"') } | Where-Object { $e = $_; -not ($allowedIgnored | Where-Object { $e -match $_ }) })
        if ($odd.Count) { & $skip "it has ignored files that aren't known to be regenerable ($($odd[0]))"; continue }

        $what = "worktree $($w.Path) (branch $(if ($w.Branch) { $w.Branch } else { 'none, detached' })): all sessions archived, last active {0:N0} h ago, clean, HEAD in $trunk, only regenerable ignored files" -f $hours
        if (-not $Remove) { Say "would reap $what"; continue }
        $out = git worktree remove $w.Path 2>&1
        if ($LASTEXITCODE -ne 0) { & $skip "git worktree remove refused ($(($out | Out-String).Trim()))"; continue }
        $note = ''
        if ($w.Branch) {
            $o2 = git -C $root branch -d $w.Branch 2>&1
            $note = if ($LASTEXITCODE -eq 0) { '; branch deleted' } else { "; branch kept ($(($o2 | Out-String).Trim()))" }
        }
        Log "REAPED $what$note"
        $reaped++
    }
    Say "$(if ($Remove) { "reaped $reaped" } else { 'dry run: nothing removed' })"
} finally { if ($lock) { $lock.Dispose() } }
