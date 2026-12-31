# Runs one of the app pipeline's scripts for this project:  pwsh -NoProfile -File .claude/pipeline.ps1 <command> [...]
# The scripts live in the Claude plugin, not here. A plugin update puts them in a new folder, so this finds them every
# time: it is the one address that workers, scheduled tasks and headless runs can rely on. Written by the pipeline's setup;
# don't edit it. Commands: work, status, test, suite, level, bump, dequeue, watch, stop, ... ("help" lists them).
$ErrorActionPreference = 'Stop'
$command = if ($args.Count) { "$($args[0])" } else { 'help' }
$rest = @($args | Select-Object -Skip 1)
$project = Split-Path $PSScriptRoot -Parent

function Find-Scripts {
    $good = { param($d) $d -and (Test-Path (Join-Path $d 'run.ps1')) -and (Test-Path (Join-Path $d 'common.ps1')) }
    # 1. Somebody working on the pipeline itself points at their copy.
    if ($env:APP_PIPELINE_HOME) { if (& $good $env:APP_PIPELINE_HOME) { return $env:APP_PIPELINE_HOME }; throw "APP_PIPELINE_HOME is $env:APP_PIPELINE_HOME, but the scripts aren't there." }
    # 2. The plugins Claude Code has installed, the latest updated first.
    $config = if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { Join-Path $HOME '.claude' }
    $record = Join-Path $config 'plugins/installed_plugins.json'
    if (Test-Path $record) {
        try {
            $all = @((Get-Content $record -Raw | ConvertFrom-Json -AsHashtable -DateKind String).plugins.Values | ForEach-Object { $_ })
            foreach ($e in ($all | Sort-Object { "$($_.lastUpdated)" } -Descending)) {
                if ($e.installPath) { $d = Join-Path $e.installPath 'skills/pipeline/scripts'; if (& $good $d) { return $d } }
            }
        } catch { }   # a format this doesn't know: look for the folder itself
    }
    # 3. The plugin cache, the newest copy first, and a skill copied into the skills folder.
    foreach ($glob in 'plugins/cache/*/*/*/skills/pipeline/scripts', 'skills/pipeline/scripts') {
        $hit = @(Get-ChildItem (Join-Path $config $glob) -Filter run.ps1 -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Where-Object { & $good $_.DirectoryName })[0]
        if ($hit) { return $hit.DirectoryName }
    }
    # 4. Where it was set up from (a plugin folder given to Claude Code by hand).
    $common = "$(git -C $project rev-parse --path-format=absolute --git-common-dir 2>$null)".Trim()
    $local = if ($common) { Join-Path (Split-Path $common -Parent) '.pipeline/local.json' }
    if ($local -and (Test-Path $local)) { $h = (Get-Content $local -Raw | ConvertFrom-Json -AsHashtable).home; if (& $good $h) { return $h } }
    throw "Can't find the app pipeline's scripts. Install or update the Claude plugin that has the 'pipeline' skill."
}

$env:APP_PIPELINE_LAUNCHED = '1'
# 75 is "start me again": the watcher asks for it when the plugin has moved or the settings have changed.
do {
    $run = Join-Path (Find-Scripts) 'run.ps1'
    & (Get-Process -Id $PID).Path -NoProfile -File $run $command @rest
} while ($LASTEXITCODE -eq 75)
exit $LASTEXITCODE
