# The pre-release lane's rules and its one job, dot-sourced by watch-releases.ps1 with $Pipe set.
#
# A pre-release is a private test build of one exact commit: version <base release>.N. Only a worker or the owner asks for
# one (work prerelease). It is never public: no release tag, no queue tag, never named like a release.
# The project's own commands (prerelease in .claude/pipeline.json) build and check it. They get PIPELINE_PRERELEASE (N),
# PIPELINE_BASE_VERSION, PIPELINE_VERSION and PIPELINE_PREVIOUS (the last release's kept files); the check also gets
# PIPELINE_ARTIFACT. refuse runs before anything is built: when it fails, its last line is the reason. Use it for what would
# hurt the person who installs it, such as a data format the released version can't open again.
# Every outside step of Invoke-Prerelease is a scriptblock the caller passes in, so the tests run it with fakes.

# Merges $ref (the latest release, or the trunk) into the checkout at $dir, so a pre-release is never built on an
# old release. Returns @{ State = 'current' | 'merged' | 'conflict'; Sha; Files }. A conflict is aborted, leaving
# the checkout as it was. $gitConfig: extra -c settings, such as an identity for the watcher's own merge commit.
function Merge-PrereleaseBase([string]$dir, [string]$ref, [string]$message, [string[]]$gitConfig = @()) {
    $cfg = @($gitConfig | ForEach-Object { '-c'; $_ })
    $ErrorActionPreference = 'Continue'
    git -C $dir merge-base --is-ancestor $ref HEAD 2>&1 | Out-Null
    if ($LASTEXITCODE -eq 0) { return @{ State = 'current'; Sha = "$(git -C $dir rev-parse HEAD)"; Files = @() } }
    if ($LASTEXITCODE -ne 1) { throw "git couldn't compare $ref with HEAD in $dir." }
    $out = @(git -C $dir @cfg merge --no-ff --no-edit -m $message $ref 2>&1 | ForEach-Object { "$_" })
    if ($LASTEXITCODE -eq 0) { return @{ State = 'merged'; Sha = "$(git -C $dir rev-parse HEAD)"; Files = @() } }
    $files = @(git -c core.quotepath=false -C $dir diff --name-only --diff-filter=U 2>$null | Where-Object { $_ })
    git -C $dir merge --abort 2>&1 | Out-Null
    if (-not $files.Count) { throw "merging $ref failed: $(($out | Select-Object -Last 3) -join ' ')" }
    @{ State = 'conflict'; Sha = ''; Files = $files }
}

# The next free N for a base release, from the rows of prereleases.csv. Numbers are never reused.
function Get-NextPrereleaseNumber($rows, [string]$base) {
    $used = @(@($rows) | Where-Object { $_ -and $_.base -eq $base } | ForEach-Object {
        if ($_.versionName -match "^$([regex]::Escape($base))\.(\d+)$") { [int]$Matches[1] } })
    $n = if ($used.Count) { ($used | Measure-Object -Maximum).Maximum + 1 } else { 1 }
    if ($n -gt 99) { throw "Pre-release numbers for $base are used up (99): release first." }
    $n
}

# The names one pre-release uses. Throws rather than ever produce a public release's name.
function Get-PrereleaseNames([string]$base, [int]$n, [string]$as) {
    if ($base -notmatch '^\d+\.\d+\.\d+$') { throw "Not a release version: '$base'." }
    if ($n -lt 1 -or $n -gt 99) { throw "Pre-release number $n is outside 1..99." }
    $file = $as.Replace('{version}', "$base.$n")
    if ($file -notmatch '-prerelease\.[A-Za-z0-9.]+$' -or $file -notmatch [regex]::Escape("$base.$n")) { throw "prerelease.as must hold {version} and end in -prerelease and an extension: '$as'." }
    [ordered]@{ VersionName = "$base.$n"; File = $file }
}

function Format-PrereleaseReport($item, [string]$state, [string]$detail) {
    $short = if ($item.Sha.Length -ge 7) { $item.Sha.Substring(0, 7) } else { $item.Sha }
    switch ($state) {
        'built'   { "$($Pipe.Tag) Pre-release $detail" }
        'refused' { "$($Pipe.Tag) Pre-release of $($item.Branch) ($short) refused: $detail Fix it, then: work prerelease -Replace." }
        default   { "$($Pipe.Tag) Pre-release of $($item.Branch) ($short) failed: $detail" }
    }
}

# What the Drive uploads move from the builds folder to "Older releases", decided here so the tests can check it. $files are
# the files in it (folders already left out), each with .id and .name; the result is the ids to move.

# The version in a file's name (app-1.11.3-release.zip, app-1.11.3.1-prerelease.zip, notes), or $null.
function Get-DriveNameVersion([string]$name) {
    if ($name -match '(\d+(?:\.\d+){2,3})') { [version]$Matches[1] }
}

# After a release upload: everything with a version lower than $ver. Versions compare part by part, so a pre-release
# of the new release (1.11.3.1 is higher than 1.11.3) stays, as does anything with no version in its name.
function Get-ReleaseTidyMoves([string]$ver, $files) {
    $v = [version]$ver
    @($files | Where-Object { $n = Get-DriveNameVersion $_.name; $n -and $n -lt $v } | ForEach-Object { $_.id })
}

# After a pre-release upload: every other pre-release ('-prerelease.zip', or Drive's '-prerelease (1).zip'), never a release.
function Get-PrereleaseTidyMoves([string]$file, $files) {
    if ($file -notmatch '\d+\.\d+\.\d+\.\d+-prerelease\.[A-Za-z0-9.]+$') { throw "Not a pre-release file name: '$file'." }
    @($files | Where-Object { $_.name -ne $file -and $_.name -match '-prerelease(?: \(\d+\))?\.[A-Za-z0-9.]+$' } | ForEach-Object { $_.id })
}

# Builds one asked-for commit. $ctx: Base, LatestTag, CsvPath, OutDir, As.
# $steps (scriptblocks): Prepare(item) -> build dir; Merge(dir) -> Merge-PrereleaseBase's result for the latest release;
# Refusal(dir) -> reason or $null; Test(dir) -> exit code; Build(dir, n) -> the built file or $null; Check(dir, file, n) ->
# what's wrong with it, or $null; Upload(path, file) -> Drive id or $null; Notify(item, text); Status(item, state);
# Cleanup(dir). Returns @{ State; Version; Report }.
function Invoke-Prerelease($item, $ctx, $steps) {
    $done = {
        param($state, $version, $text)
        & $steps.Status $item $state
        & $steps.Notify $item $text
        @{ State = $state; Version = $version; Report = $text }
    }
    if (-not $ctx.LatestTag) { return (& $done 'refused' $null (Format-PrereleaseReport $item 'refused' 'there is no release yet to build it on.')) }

    $rows = if (Test-Path $ctx.CsvPath) { @(Import-Csv $ctx.CsvPath) } else { @() }
    try { $n = Get-NextPrereleaseNumber $rows $ctx.Base } catch { return (& $done 'failed' $null (Format-PrereleaseReport $item 'failed' $_.Exception.Message)) }
    $names = Get-PrereleaseNames $ctx.Base $n $ctx.As
    & $steps.Status $item 'building'
    $dir = $null
    try {
        $dir = & $steps.Prepare $item
        $merge = & $steps.Merge $dir
        if ($merge.State -eq 'conflict') {
            return (& $done 'refused' $null (Format-PrereleaseReport $item 'refused' ("$($ctx.LatestTag) doesn't merge in cleanly " +
                "(conflicts in $(($merge.Files | Select-Object -First 6) -join ', ')): merge $($Pipe.Main) into the branch and resolve it.")))
        }
        $merged = if ($merge.State -eq 'merged') { " with $($ctx.LatestTag) merged in" } else { '' }
        $why = & $steps.Refusal $dir
        if ($why) { return (& $done 'refused' $null (Format-PrereleaseReport $item 'refused' $why)) }
        $code = & $steps.Test $dir
        if ($code -ne 0) { return (& $done 'failed' $null (Format-PrereleaseReport $item 'failed' "the tests failed (exit $code); see .pipeline/logs/prerelease-test.log.")) }
        $built = & $steps.Build $dir $n
        if (-not ($built -and (Test-Path $built))) { return (& $done 'failed' $null (Format-PrereleaseReport $item 'failed' 'the build failed; see the watcher log.')) }
        $wrong = & $steps.Check $dir $built $n
        if ($wrong) { return (& $done 'failed' $null (Format-PrereleaseReport $item 'failed' "the build is wrong: $wrong")) }

        New-Item -ItemType Directory -Force $ctx.OutDir | Out-Null
        $kept = Join-Path $ctx.OutDir $names.File
        Copy-Item $built $kept -Force
        $id = & $steps.Upload $kept $names.File
        [pscustomobject][ordered]@{
            time = (Get-Date).ToUniversalTime().ToString('o'); branch = $item.Branch; commit = $item.Sha; base = $ctx.Base
            versionName = $names.VersionName; file = $names.File; driveId = "$id"
        } | Export-Csv $ctx.CsvPath -Append
        $where = if ($id) { "Drive: $($names.File) (https://drive.google.com/file/d/$id/view)." } else { "It's at $kept." }
        $text = "$($names.VersionName) of $($item.Branch) ($($item.Sha.Substring(0, 7))$merged) is built on $($ctx.Base). Not public. $where"
        & $done 'built' $names.VersionName (Format-PrereleaseReport $item 'built' $text)
    } finally {
        if ($dir) { & $steps.Cleanup $dir }
    }
}
