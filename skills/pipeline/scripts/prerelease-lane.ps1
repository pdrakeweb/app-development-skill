# The watcher's pre-release lane: the real steps around Invoke-Prerelease (prerelease-plan.ps1 has the rules). Dot-sourced by
# watch-releases.ps1, whose names it uses. One at a time, only when no release is due, in a throwaway worktree: the latest
# release merged in, the tests, the project's own build and check, then the file is kept in .pipeline/prereleases and, when
# uploads are on, put in the Drive folder beside the releases.
$preOn = [bool]$Pipe.Settings.prerelease.enabled
$preOut = Join-Path $Pipe.Dir 'prereleases'
$preCsv = Join-Path $state 'prereleases.csv'             # one row per built pre-release: its N, file and Drive id
$preDone = Join-Path $state 'prereleases-done.txt'       # every finished job, tab-separated: branch sha state time version detail
$preNow = Join-Path $state 'prerelease-now.json'         # the job being built, for the board
$preBuildDir = Join-Path $Pipe.Dir 'prerelease-build'
$script:preAsked = @()

# What's asked for and not yet handled, oldest first: @{ Branch; Sha; Worktree; Summary; At }.
function Get-PrereleaseQueue {
    $ErrorActionPreference = 'Continue'
    git fetch $remote --prune --no-tags --quiet '+refs/tags/prerelease/*:refs/app-pipeline/prerelease/*' 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "git fetch of the pre-release tags failed (exit $LASTEXITCODE)" }
    $done = if (Test-Path $preDone) { @(Get-Content $preDone | ForEach-Object { $p = $_ -split "`t"; "$($p[0])@$($p[1])" }) } else { @() }
    foreach ($l in @(git for-each-ref --sort=committerdate --format='%(objectname) %(refname)' refs/app-pipeline/prerelease/)) {
        if (-not $l) { continue }
        $sha, $ref = $l -split ' ', 2
        $sha = (git rev-parse "$sha^{commit}" 2>$null)
        $branch = $ref -replace '^refs/app-pipeline/prerelease/', ''
        if (-not (Test-TakenName $branch "prerelease/$branch")) { continue }
        if (-not $sha -or $done -contains "$branch@$sha") { continue }
        $f = Join-Path $workDir "prerelease/$(Get-SafeName $branch).json"
        $e = if (Test-Path $f) { try { Get-Content $f -Raw | ConvertFrom-Json } catch { $null } }
        [pscustomobject]@{ Branch = $branch; Sha = $sha; Worktree = $(if ($e -and $e.sha -eq $sha) { $e.worktree }); Summary = $(if ($e) { $e.summary }); At = $(if ($e) { $e.at }) }
    }
}

# Puts one pre-release in Drive beside the releases and moves older pre-releases there to Older releases. Returns the Drive
# id, or nothing.
function Send-PrereleaseToDrive([string]$path, [string]$file) {
    if (-not $driveOn) { return }
    try { $up = Send-DriveUpload $path $file $Pipe.Settings.drive.builds }
    catch { Log "PRERELEASE: Drive upload of $file failed: $($_.Exception.Message)"; return }
    try {
        $moved = Move-DriveTidy $up { param($f) Get-PrereleaseTidyMoves $file $f }
        Log "PRERELEASE: $file is uploaded; moved $moved older pre-release(s) to Older releases."
    } catch { Log "PRERELEASE: $file is uploaded; couldn't move the older pre-releases ($($_.Exception.Message))." }
    $up.Id
}

# One of the project's own pre-release commands. Returns @{ Code; Last = its last line }.
function Invoke-PrereleaseCommand([string]$command, [string]$dir, [string]$name, [double]$minutes) {
    $log = Join-Path $logs "prerelease-$name.log"
    $code = Invoke-CommandLine (Expand-Command $Pipe $command) $dir $log $minutes
    @{ Code = $code; Log = $log; Last = "$(@(Get-Content $log -ErrorAction SilentlyContinue | Where-Object { $_.Trim() })[-1])" }
}

function Invoke-PrereleaseLane {
    if (-not $preOn) { return }
    $script:preAsked = @(Get-PrereleaseQueue)
    if (-not $script:preAsked.Count) { return }
    # Releases first: nothing is built while an integration could run.
    if (@($script:view.Queue | Where-Object { $_ -and $_.Tries -lt $MaxAttempts }).Count) { return }
    $lock = Open-Lock $Pipe
    if (-not $lock) { Log 'PRERELEASE: the integration lock is held; waiting.'; return }
    try {
        $own = $Pipe.Settings.prerelease; $tag = Get-LatestTag $Pipe
        $previous = Join-Path $Pipe.Releases $tag
        $ctx = @{ Base = $tag -replace '^v', ''; LatestTag = $tag; CsvPath = $preCsv; OutDir = $preOut; As = $own.as }
        $env:PIPELINE_BASE_VERSION = $ctx.Base; $env:PIPELINE_PREVIOUS = if ($tag -and (Test-Path $previous)) { $previous } else { '' }
        $item = $script:preAsked[0]
        Log "PRERELEASE: $($item.Branch) at $($item.Sha.Substring(0, 7)) on $tag."
        $steps = @{
            Prepare = { param($i)
                $ErrorActionPreference = 'Continue'
                if (Test-Path $preBuildDir) { git worktree remove --force $preBuildDir 2>&1 | Out-Null; Remove-Item $preBuildDir -Recurse -Force -ErrorAction SilentlyContinue }
                git worktree prune 2>&1 | Out-Null
                git worktree add --detach $preBuildDir $i.Sha 2>&1 | Out-Null
                if ($LASTEXITCODE -ne 0) { throw "couldn't make the build worktree at $preBuildDir" }
                Copy-LocalFiles $preBuildDir
                $preBuildDir
            }
            # A commit behind the latest release gets it merged in here, in the build worktree only: nothing goes back to
            # the branch, and the commit is the watcher's own, never pushed.
            Merge = { param($d)
                $r = Merge-PrereleaseBase $d $ctx.LatestTag "Merge $($ctx.LatestTag) for a pre-release" @("user.name=$($Pipe.Name) release watcher", 'user.email=watcher@localhost')
                if ($r.State -ne 'current') { Log "PRERELEASE: merging $($ctx.LatestTag) in: $($r.State) $($r.Files -join ', ')" }
                $r
            }
            Refusal = { param($d)
                if (-not $own.build -or -not $own.artifact) { return "this project has no prerelease.build and prerelease.artifact in .claude/pipeline.json." }
                if ($own.refuse) { $r = Invoke-PrereleaseCommand $own.refuse $d 'refuse' 10; if ($r.Code) { $r.Last } }
            }
            Test = { param($d) if ($Pipe.Settings.test) { (Invoke-PrereleaseCommand $Pipe.Settings.test $d 'test' 60).Code } else { 0 } }
            Build = { param($d, $n)
                $env:PIPELINE_PRERELEASE = "$n"; $env:PIPELINE_VERSION = "$($ctx.Base).$n"
                $r = Invoke-PrereleaseCommand $own.build $d 'build' 60
                if ($r.Code) { Log "PRERELEASE: the build failed (exit $($r.Code)). Log $($r.Log)."; return }
                $found = @(Get-ChildItem (Join-Path $d $own.artifact) -File -ErrorAction SilentlyContinue); if ($found.Count -eq 1) { $found[0].FullName }
            }
            Check = { param($d, $file, $n)
                if (-not $own.check) { return }
                $env:PIPELINE_ARTIFACT = $file; $r = Invoke-PrereleaseCommand $own.check $d 'check' 30
                if ($r.Code) { $r.Last }
            }
            Upload = { param($path, $file) Send-PrereleaseToDrive $path $file }
            Notify = { param($i, $text)
                $s = if ($i.Worktree) { Get-LiveSession $i.Worktree }
                $sent = if ($s -and $s.Name) { Send-SessionMessage $s.Name $text } else { $false }
                if (-not $sent) { $null = Send-OwnerPush $text.Replace($Pipe.Tag, "$($Pipe.Name):") }
            }
            Status = { param($i, $st)
                if ($st -eq 'building') { [ordered]@{ branch = $i.Branch; sha = $i.Sha; at = (Get-Date).ToUniversalTime().ToString('o') } | ConvertTo-Json | Set-Content $preNow -Encoding utf8 }
            }
            Cleanup = { param($d)
                $ErrorActionPreference = 'Continue'
                git worktree remove --force $d 2>&1 | Out-Null
                git worktree prune 2>&1 | Out-Null
            }
        }
        $r = try { Invoke-Prerelease $item $ctx $steps } catch {
            $text = Format-PrereleaseReport $item 'failed' "$($_.Exception.Message)"
            try { & $steps.Notify $item $text } catch { Log "PRERELEASE: couldn't report: $($_.Exception.Message)" }
            @{ State = 'failed'; Version = ''; Report = $text }
        }
        $detail = $r.Report.Replace("$($Pipe.Tag) Pre-release ", '') -replace "[`t`r`n]", ' '
        if ($r.State -eq 'built') {
            $row = @(Import-Csv $preCsv) | Select-Object -Last 1
            $detail = if ($row.driveId) { "https://drive.google.com/file/d/$($row.driveId)/view" } else { Join-Path $preOut $row.file }
        }
        "$($item.Branch)`t$($item.Sha)`t$($r.State)`t$((Get-Date).ToUniversalTime().ToString('o'))`t$($r.Version)`t$detail" | Add-Content $preDone
        Log "PRERELEASE: $($item.Branch) $($r.State)$(if ($r.Version) { " as $($r.Version)" }): $detail"
    } finally {
        Remove-Item $preNow -ErrorAction SilentlyContinue
        Remove-Item Env:PIPELINE_BASE_VERSION, Env:PIPELINE_PREVIOUS, Env:PIPELINE_PRERELEASE, Env:PIPELINE_VERSION, Env:PIPELINE_ARTIFACT -ErrorAction SilentlyContinue
        $lock.Dispose()
    }
}

# The board's Pre-releases rows, newest first: building, asked, then the last ten finished.
function Get-PrereleaseBoard {
    $rows = @()
    $now = if (Test-Path $preNow) { try { Get-Content $preNow -Raw | ConvertFrom-Json } catch { $null } }
    if ($now) { $rows += [ordered]@{ when = $now.at; version = ''; branch = $now.branch; state = 'building'; detail = '' } }
    foreach ($a in @($script:preAsked | Where-Object { $_ -and -not ($now -and $now.branch -eq $_.Branch -and $now.sha -eq $_.Sha) })) {
        $rows += [ordered]@{ when = "$($a.At)"; version = ''; branch = $a.Branch; state = 'asked'; detail = "$($a.Summary)" }
    }
    # @(...) around the whole if: an if whose branch yields @() assigns $null, and Reverse($null) throws.
    [object[]]$done = @(if (Test-Path $preDone) { Get-Content $preDone | Where-Object { $_ } | Select-Object -Last 10 })
    [array]::Reverse($done)
    foreach ($l in $done) {
        $p = $l -split "`t"
        if ($p.Count -lt 6) { continue }
        $rows += [ordered]@{ when = $p[3]; version = $p[4]; branch = $p[0]; state = $p[2]; detail = $p[5] }
    }
    $rows
}