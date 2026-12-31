# The pipeline's commands, for the project the current folder is in. Projects call it through their launcher:
#   pwsh -NoProfile -File .claude/pipeline.ps1 <command> [...]
$ErrorActionPreference = 'Stop'
$command = if ($args.Count) { "$($args[0])" } else { 'help' }
$rest = @($args | Select-Object -Skip 1)
$table = [ordered]@{
    'work'            = @('worker', 'work.ps1', 'register, update, queue or cancel a piece of work')
    'plan'            = @('worker', 'dispatch', 'size a request (the dispatch command uses it)')
    'test'            = @('worker', 'test.ps1', "the project's tests, with a one-line verdict")
    'doc'             = @('worker', 'doc.ps1', 'read a big Markdown file by section')
    'quiet'           = @('worker', 'quiet.ps1', 'run a command, keep its output in a log, print the verdict')
    'yield'           = @('worker', 'yield.ps1', 'run a device test that makes way for an integration')
    'check-scripts'   = @('worker', 'check-scripts.ps1', "PowerShell scripts that don't parse, or overwrite a parameter")
    'status'          = @('worker', 'status.ps1', "what is queued, running and turned on here")
    'remove-worktree' = @('worker', 'remove-worktree.ps1', "remove a merged branch's worktree")
    'reap-worktrees'  = @('worker', 'reap-worktrees.ps1', "remove finished sessions' worktrees")
    'preflight'       = @('integrate', 'preflight.ps1', 'may an integration start now?')
    'suite'           = @('integrate', 'integration-suite.ps1', 'the checks a change needs')
    'reverts'         = @('integrate', 'reverts.ps1', "a branch's reverts to undo before it is merged again")
    'push'            = @('integrate', 'push-trunk.ps1', 'push the trunk and its tag, or put both back')
    'trailers'        = @('integrate', 'trailers.ps1', 'lines a commit message must have')
    'tests'           = @('integrate', 'release-tests.ps1', 'the device tests a release runs, and when all last passed')
    'level'           = @('integrate', 'release-level.ps1', 'point, minor or major')
    'bump'            = @('integrate', 'bump-version.ps1', 'write the next version')
    'artifacts'       = @('integrate', 'artifacts.ps1', "keep a release's files")
    'dequeue'         = @('integrate', 'dequeue.ps1', 'take a handled commit off the queue')
    'watch'           = @('watcher', 'watch-releases.ps1', 'watch the queue and integrate what arrives')
    'remote'          = @('watcher', 'start-remote-server.ps1', 'take sessions started from a phone')
    'autostart'       = @('watcher', 'install-autostart.ps1', 'start the watcher at sign-in, or stop doing so')
    'stop'            = @('watcher', 'stop-services.ps1', 'stop the watcher cleanly')
    'token'           = @('watcher', 'set-watcher-token.ps1', "store the watcher's own sign-in (you run it)")
    'drive'           = @('watcher', 'drive-api.ps1', 'connect Google Drive for release uploads (you run it)')
}
if ($command -in 'help', '-h', '--help') {
    foreach ($k in $table.Keys) { '{0,-16} {1}' -f $k, $table[$k][2] }
    exit 0
}
if (-not $table.Contains($command)) { Write-Host "No command '$command'. Try: help"; exit 64 }
. (Join-Path $PSScriptRoot 'common.ps1')
try { $Pipe = Get-Pipeline } catch { Write-Host $_.Exception.Message; exit 78 }
$part, $script, $null = $table[$command]
if (@($Pipe.Settings.parts) -notcontains $part) { Write-Host "'$command' belongs to the $part part, which this project hasn't turned on (parts in .claude/pipeline.json)."; exit 78 }
$path = if ($script -eq 'dispatch') { [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../dispatch/scripts/dispatch-plan.ps1')) } else { Join-Path $PSScriptRoot $script }
# A process of its own: arguments arrive exactly as typed, and the exit code is the script's.
& (Get-Process -Id $PID).Path -NoProfile -File $path @rest
exit $LASTEXITCODE
