# Which Claude sessions are open on this computer, and where: Claude Code keeps one small file per running session. Dot-source
# it, with $Pipe set. Functions only.

function Get-BranchWorktree([string]$branch) {
    $path = $null
    foreach ($l in (git -C $Pipe.Root worktree list --porcelain)) {
        if ($l -like 'worktree *') { $path = $l.Substring(9) }
        elseif ($l -eq "branch refs/heads/$branch") { return $path }
    }
    $null
}
# Where the worker that queued $branch is. Its worktree goes on to a fresh branch once it has queued, so work notes it.
function Get-WorkerWorktree([string]$branch) {
    $wt = Get-BranchWorktree $branch; if ($wt) { return $wt }
    $f = Join-Path $Pipe.Work "sent/$(Get-SafeName $branch).json"
    if (Test-Path $f) { $wt = (Get-Content $f -Raw | ConvertFrom-Json).worktree; if ($wt -and (Test-Path $wt)) { return $wt } }
    $null
}
# The live Claude session working in $dir (its cwd is $dir or inside it), as @{ Name; Pid }, or $null. Name is what
# SendMessage addresses. Interactive sessions win over headless ones.
function Get-LiveSession([string]$dir, [switch]$Exact, [switch]$InteractiveOnly) {
    if (-not $dir) { return $null }
    $want = Get-NormalPath $dir
    $hits = foreach ($f in (Get-ChildItem (Get-SessionsFolder) -Filter *.json -ErrorAction SilentlyContinue)) {
        try { $s = Get-Content $f.FullName -Raw | ConvertFrom-Json } catch { continue }
        if (-not $s.cwd) { continue }
        $cwd = Get-NormalPath $s.cwd
        if ($InteractiveOnly -and $s.kind -ne 'interactive') { continue }
        if (($cwd -eq $want -or (-not $Exact -and $cwd.StartsWith("$want\"))) -and (Get-Process -Id ([int]$f.BaseName) -ErrorAction SilentlyContinue)) {
            @{ Name = $s.name; Id = $s.hostSessionId; Pid = [int]$f.BaseName; Interactive = ($s.kind -eq 'interactive'); Status = $s.status; StatusAt = $s.statusUpdatedAt }
        }
    }
    @($hits) | Sort-Object { -not $_.Interactive } | Select-Object -First 1
}
# The open sessions in this repository that ask the owner something now (a question or a permission), for the board.
function Get-WaitingSessions {
    foreach ($f in (Get-ChildItem (Get-SessionsFolder) -Filter *.json -ErrorAction SilentlyContinue)) {
        try { $s = Get-Content $f.FullName -Raw | ConvertFrom-Json } catch { continue }
        if ($s.status -ne 'waiting' -or -not $s.hostSessionId -or -not $s.cwd) { continue }
        if (-not "$($s.cwd -replace '/', '\')\".StartsWith("$($Pipe.Root)\", 'OrdinalIgnoreCase')) { continue }
        if (-not (Get-Process -Id ([int]$f.BaseName) -ErrorAction SilentlyContinue)) { continue }
        [ordered]@{ sessionId = $s.hostSessionId; session = $s.name; branch = [string](git -C $s.cwd branch --show-current 2>$null) }
    }
}
function Test-LiveSessionIn([string]$dir) { [bool](Get-LiveSession $dir) }
# The board's state for a session whose last turn ended more than 3 minutes ago: waiting for the owner only when it asks.
function Get-WorkerStatus([string]$sessionStatus, [bool]$childWork) {
    if ($sessionStatus -eq 'waiting') { 'paused' } elseif ($childWork) { 'busy' } else { 'idle' }
}
# Whether the session $sessionPid still has a command running (a background shell: a test run, a build). Its direct
# children are always conhost and two cmd.exe hosting its MCP servers; a running command is a bash or pwsh beside them.
function Test-ChildWork([int]$sessionPid) {
    [bool](Get-CimInstance Win32_Process -Filter "ParentProcessId=$sessionPid" -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -in 'bash.exe', 'pwsh.exe', 'powershell.exe' })
}
