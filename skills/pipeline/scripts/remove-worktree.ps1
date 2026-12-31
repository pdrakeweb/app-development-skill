# Removes a merged branch's worktree and the branch, unless a live Claude session is working in that worktree, or it holds a
# file git ignores and nobody can make again.
# Prints one line saying what it did; the coordinator puts it in the history line. Exit 0 either way.
#   remove-worktree <branch>
param([Parameter(Mandatory)] [string]$Branch)
. (Join-Path $PSScriptRoot 'common.ps1')
$Pipe = Get-Pipeline; $root = $Pipe.Root; $trunk = $Pipe.Trunk
$ErrorActionPreference = 'Continue'
if ($Branch -eq $trunk) { Write-Output "kept ${Branch}: it's the trunk"; exit 0 }

$path = $null; $fresh = $null
foreach ($l in (git worktree list --porcelain)) {
    if ($l -like 'worktree *') { $p = $l.Substring(9) }
    elseif ($l -eq "branch refs/heads/$Branch") { $path = $p; break }
}

# A worker goes on to a fresh branch once it has queued. Then its worktree goes too, if nothing has been done there since.
if (-not $path) {
    $record = Join-Path $root ".pipeline/work/sent/$($Branch -replace '[^A-Za-z0-9._-]', '-').json"
    $wt = if (Test-Path $record) { (Get-Content $record -Raw | ConvertFrom-Json).worktree }
    if ($wt -and (Test-Path $wt)) {
        $on = "$(git -C $wt branch --show-current)".Trim()
        git -C $wt merge-base --is-ancestor HEAD $trunk
        if ($LASTEXITCODE -eq 0 -and $on -and $on -ne $trunk -and -not (git -C $wt status --porcelain)) { $path = $wt; $fresh = $on }
    }
}

# Never the main checkout, whatever is checked out there.
if ($path -and (Get-NormalPath $path) -eq (Get-NormalPath $root)) { Write-Output "kept ${Branch}: it's checked out in the main checkout"; exit 0 }

if ($path) {
    $want = Get-NormalPath $path
    foreach ($f in (Get-ChildItem (Get-SessionsFolder) -Filter *.json -ErrorAction SilentlyContinue)) {
        try { $s = Get-Content $f.FullName -Raw | ConvertFrom-Json } catch { continue }
        $cwd = if ($s.cwd) { Get-NormalPath $s.cwd } else { '' }
        if ($cwd -and ($cwd -eq $want -or $cwd.StartsWith("$want\")) -and (Get-Process -Id ([int]$f.BaseName) -ErrorAction SilentlyContinue)) {
            if ($fresh) {   # it has moved on to its next change: only the merged branch goes
                $out = git branch -d $Branch 2>&1
                Write-Output "kept worktree ${path}: a live session (pid $($f.BaseName)) is open in it, now on $fresh; $(if ($LASTEXITCODE -eq 0) { "branch $Branch deleted" } else { "branch $Branch kept ($(($out | Out-String).Trim()))" })"
                exit 0
            }
            Write-Output "kept worktree $path and branch ${Branch}: a live session (pid $($f.BaseName)$(if ($s.name) { ", '$($s.name)'" })) is open in it"
            exit 0
        }
    }
    # git refuses for a changed or untracked file, but deletes an ignored one without a word.
    $odd = @(Get-OddIgnored $Pipe $path)
    if ($odd.Count) { Write-Output "kept worktree $path and branch ${Branch}: it has a file git ignores, which may be the only copy ($($odd[0])$(if ($odd.Count -gt 1) { " and $($odd.Count - 1) more" })). One that can go belongs in worktrees.ignored"; exit 0 }
    $out = git worktree remove $path 2>&1
    if ($LASTEXITCODE -ne 0) { Write-Output "kept worktree $path and branch ${Branch}: git worktree remove refused ($(($out | Out-String).Trim()))"; exit 0 }
}
if ($fresh) { git branch -d $fresh 2>&1 | Out-Null }
$out = git branch -d $Branch 2>&1
$branchNote = if ($LASTEXITCODE -eq 0) { 'branch deleted' } else { "branch kept ($(($out | Out-String).Trim()))" }
Write-Output "$(if ($path) { "worktree $path removed" } else { 'no worktree' }); $branchNote"
