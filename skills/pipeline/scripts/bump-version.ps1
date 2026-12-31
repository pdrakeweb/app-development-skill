# Writes the next version by the release level:
#   point (default)  X.Y.Z -> X.Y.(Z+1)     minor  X.Y.Z -> X.(Y+1).0     major  X.Y.Z -> (X+1).0.0
# and adds one to the build number when the project has one (version.code).
# Prints "<version> <build number or -> <file or ->": "-" as the file means the project keeps its version only in its tags,
# so there is nothing to commit. Fails loudly unless each pattern is found exactly once: a version written in the wrong
# place, or in only one of two, is worse than a stop.
param([ValidateSet('point', 'minor', 'major')] [string]$Level = 'point', [switch]$DryRun)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')
$Pipe = Get-Pipeline; $v = $Pipe.Settings.version
if (-not $v.file) { $trouble = Get-TagTrouble $Pipe 'HEAD'; if ($trouble) { throw $trouble }; "$(Get-FreeVersion $Pipe (Get-VersionAt $Pipe 'HEAD') $Level) - -"; exit 0 }
$file = Join-Path (git rev-parse --show-toplevel).Trim() $v.file
$text = [IO.File]::ReadAllText($file)
$one = { param($rx, $what) $m = $rx.Matches($text); if ($m.Count -ne 1) { throw "Expected one $what in $($v.file), found $($m.Count)." }; $m[0] }
$put = { param($group, $new) $text.Remove($group.Index, $group.Length).Insert($group.Index, $new) }
$m = & $one (Get-VersionPattern $v.pattern) 'version'
$version = Get-FreeVersion $Pipe $m.Groups['version'].Value $Level
$text = & $put $m.Groups['version'] $version
$code = '-'
if ($v.code) {
    $c = & $one (Get-CodePattern $v.code) 'build number'
    $code = [string]([long]$c.Groups['code'].Value + 1); $text = & $put $c.Groups['code'] $code
}
if (-not $DryRun) { [IO.File]::WriteAllText($file, $text, [Text.UTF8Encoding]::new($false)) }
"$version $code $($v.file)"
