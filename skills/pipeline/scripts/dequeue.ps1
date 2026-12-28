# Takes one handled commit off the queue: deletes ready/<branch> on the remote, but only if it still names that commit, in
# case the worker queued a newer one meanwhile. Prints one line. Exit 0 if it's gone or is newer work, 1 if git failed.
#   dequeue <branch> <full sha>
param([Parameter(Mandatory)] [string]$Branch, [Parameter(Mandatory)] [string]$Sha)
. (Join-Path $PSScriptRoot 'common.ps1')
$Pipe = Get-Pipeline; $remote = $Pipe.Remote
$refs = @(git ls-remote $remote "refs/tags/ready/$Branch" "refs/heads/ready/$Branch")   # the second: a branch of that name counts too
if ($LASTEXITCODE -ne 0) { Write-Output 'git ls-remote failed'; exit 1 }
$done = 'nothing was queued'
foreach ($l in ($refs | Where-Object { $_ })) {
    $s, $ref = $l -split '\s+'
    if ($s -ne $Sha) { $done = "left $ref alone: it's a different commit ($($s.Substring(0, 7))), for a later run"; continue }
    $out = git push "--force-with-lease=${ref}:$Sha" $remote ":$ref" 2>&1
    if ($LASTEXITCODE -ne 0) { Write-Output "couldn't delete ${ref}: $(($out | Out-String).Trim())"; exit 1 }
    $done = "dequeued $ref"
}
Write-Output $done
