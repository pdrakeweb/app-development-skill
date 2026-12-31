# Puts the trunk back where the remote has it after a coordinator that crashed or was stopped. Dot-source it after common.ps1.
# What such a run merged was never tested, and the next push would take it along. It undoes only what is surely the coordinator's
# (its own commit messages, made since the run began) and never forces: anything else stops it, for a person to look at.

function Test-OwnCommit([string]$Subject) {
    $Subject -cmatch '^Integrate \S+ \(ready [0-9a-f]{7}\)' -or $Subject -cmatch '^(Revert|Reapply) ".*Integrate \S+ \(ready ' -or $Subject -cmatch '^Release v\d+\.\d+\.\d+: '
}

# Returns what it did, as sentences, or nothing. Throws when it can't tell, or when git refuses.
function Restore-Trunk($Pipe, [datetime]$Since) {
    $ErrorActionPreference = 'Continue'; $did = @(); $top = $Pipe.Root; $trunk = $Pipe.Trunk; $main = "refs/remotes/$($Pipe.Main)"
    function Invoke-Git { $o = @(git -C $top @args 2>&1 | ForEach-Object { "$_" }); if ($LASTEXITCODE -ne 0) { throw "git $($args -join ' '): $($o -join ' ')" }; $o }
    $on = "$(Invoke-Git branch --show-current)"; if ($on -ne $trunk) { throw "the main checkout is on '$on'" }
    foreach ($x in 'merge', 'revert') {
        $h, $m = @("$($x.ToUpperInvariant())_HEAD", 'MERGE_MSG' | ForEach-Object { "$(Invoke-Git rev-parse --path-format=absolute --git-path $_)" })
        if (-not (Test-Path -LiteralPath $h)) { continue }
        $what = if (Test-Path -LiteralPath $m) { "$(Get-Content -LiteralPath $m -TotalCount 1)" }
        if (-not (Test-OwnCommit $what)) { throw "a $x that isn't the coordinator's is under way ('$what')" }
        $null = Invoke-Git $x --abort; $did += "Its $x, half done, is undone."
    }
    # The new version written and not yet committed. Only if nothing else in that file changed: it may be someone's edit.
    $v = $Pipe.Settings.version
    if ($v.file -and (Invoke-Git status --porcelain --untracked-files=no -- $v.file)) {
        $blank = {
            param([string]$text) $text = $text.Replace("`r`n", "`n").TrimEnd("`n")
            foreach ($g in @(@{ Rx = Get-VersionPattern $v.pattern; Part = 'version' }; if ($v.code) { @{ Rx = Get-CodePattern $v.code; Part = 'code' } })) { $f = $g.Rx.Match($text).Groups[$g.Part]; if ($f.Success) { $text = $text.Remove($f.Index, $f.Length) } }
            $text
        }
        if ((& $blank ([IO.File]::ReadAllText((Join-Path $top $v.file)))) -ceq (& $blank ((Invoke-Git show "HEAD:$($v.file)") -join "`n"))) { $null = Invoke-Git checkout HEAD -- $v.file; $did += "The version in $($v.file) is back." }
    }
    $null = Invoke-Git fetch --no-tags $Pipe.Remote "+refs/heads/${trunk}:$main"      # its push may have arrived
    $ahead = @(Invoke-Git log --first-parent '--format=%H %ct %s' "$main..refs/heads/$trunk" | Where-Object { $_ } | ForEach-Object { $s, $t, $title = $_ -split ' ', 3; @{ Sha = $s; At = [long]$t; Title = $title } })
    if ($ahead.Count) {
        $from = [DateTimeOffset]::new($Since.ToUniversalTime()).ToUnixTimeSeconds() - 5
        $other = @($ahead | Where-Object { $_.At -lt $from -or -not (Test-OwnCommit $_.Title) })
        if ($other.Count) { throw "'$($other[0].Title)' isn't on $($Pipe.Main), and isn't the coordinator's" }
        foreach ($a in $ahead) {
            foreach ($t in @(Invoke-Git tag --points-at $a.Sha --list 'v*' | Where-Object { $_ })) { if (-not (Invoke-Git ls-remote $Pipe.Remote "refs/tags/$t")) { $null = Invoke-Git tag -d $t } }
        }
        $null = Invoke-Git reset --keep $main
        $did += "$($ahead.Count) commit$(if ($ahead.Count -gt 1) { 's' }) it never pushed $(if ($ahead.Count -gt 1) { 'are' } else { 'is' }) off $trunk (last $($ahead[0].Sha.Substring(0, 7))); the queue still has the work."
    }
    $did -join ' '
}
