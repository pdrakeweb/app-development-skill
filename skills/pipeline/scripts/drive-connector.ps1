# The Drive connector (claude.ai's Google Drive tools, through one headless run of a small model) as the fallback for the
# release watcher's uploads while drive-api.ps1 isn't connected, for an owner who won't give a script a sign-in of its own.
# Its create_file refuses files over about 7.2 MB (HTTP 413), so bigger files are refused here before any run.
# Dot-source for the functions, with $Pipe set. Send-DriveFileViaConnector and Move-DriveFilesViaConnector mirror
# Send-DriveFile and Move-DriveFiles; the upload run also lists the folder, so the tidy rules (Get-*TidyMoves) stay the tested ones.

$script:DriveConnectorRoot = $Pipe.Root
$script:DriveConnectorTools = 'ToolSearch,mcp__claude_ai_Google_Drive__search_files,mcp__claude_ai_Google_Drive__create_file,mcp__claude_ai_Google_Drive__update_file'
$script:DriveConnectorLimit = 7500000   # bytes: just under this went through, 7.76 MB was refused

function Test-DriveConnectorFits([long]$size) { $size -le $script:DriveConnectorLimit }

# One headless run with only the Drive tools. The setup token can't reach claude.ai connectors, so the run uses the
# normal sign-in; the token is put back afterwards.
# It runs in a job: called straight from the watcher (a headless scheduled task) the run never returned,
# while the same call in a job finished in about a minute. A run past $timeoutSec is stopped and counts as failed.
function Invoke-DriveConnector([string]$prompt, [string]$label, [int]$timeoutSec = 600) {
    $exe = if ($Pipe.Settings.watcher.claude) { $Pipe.Settings.watcher.claude } else { (Get-Command claude -ErrorAction Stop).Source }
    $runLog = Join-Path $script:DriveConnectorRoot ".pipeline/logs/drive-$label-$(Get-Date -Format 'yyyyMMdd-HHmmss').log"
    $job = Start-Job -ArgumentList $exe, $prompt, $script:DriveConnectorTools, $script:DriveConnectorRoot {
        param($exe, $prompt, $tools, $root)
        Set-Location $root
        Remove-Item Env:CLAUDE_CODE_OAUTH_TOKEN -ErrorAction SilentlyContinue
        $ErrorActionPreference = 'Continue'
        & $exe -p $prompt --model haiku --allowedTools $tools *>&1 | ForEach-Object { "$_" }
    }
    $out = if (Wait-Job $job -Timeout $timeoutSec) { @(Receive-Job $job 2>&1 | ForEach-Object { "$_" }) }
           else { Stop-Job $job; @("FAILED the Drive connector run took over $timeoutSec s and was stopped") }
    Remove-Job $job -Force
    $out | Set-Content $runLog
    [pscustomobject]@{ Log = $runLog; Lines = $out }
}

# The upload run's reply: UPLOADED <id> <size>, then FILE <id> <title> lines. Throws unless the size matches.
function Read-DriveConnectorUpload([string[]]$lines, [long]$size, [string]$runLog) {
    $up = $lines | Where-Object { $_ -match '^UPLOADED (\S+) (\d+)\s*$' } | Select-Object -Last 1
    if (-not $up -or $up -notmatch '^UPLOADED (\S+) (\d+)\s*$' -or [long]$Matches[2] -ne $size) {
        throw "the Drive connector didn't confirm the upload: $(($lines | Select-Object -Last 2) -join ' | '). If the normal sign-in expired, run 'claude auth login'. Log $runLog."
    }
    $id = $Matches[1]
    $files = @($lines | Where-Object { $_ -match '^FILE (\S+) (.+?)\s*$' } | ForEach-Object {
        $null = $_ -match '^FILE (\S+) (.+?)\s*$'; [pscustomobject]@{ id = $Matches[1]; name = $Matches[2] } })
    [pscustomobject]@{ Id = $id; Files = $files }
}

# Uploads one file into $folder (skipping it if a same-named, same-sized file is there) and lists that folder's files.
# Returns .Id and .Files (each .id and .name, folders left out).
function Send-DriveFileViaConnector([string]$path, [string]$name, [string]$folder) {
    $size = (Get-Item $path).Length
    if (-not (Test-DriveConnectorFits $size)) {
        throw "$name is $([math]::Round($size / 1MB, 1)) MB, over the Drive connector's limit of about 7.2 MB."
    }
    $hash = (Get-FileHash $path -Algorithm SHA256).Hash.ToLower()
    $fwd = $path -replace '\\', '/'
    $prompt = @"
Upload one file to Google Drive with the Drive tools, then reply with only the lines described here.
1. search_files with query: parentId = '$folder' and title = '$name'
   If a file with that title and fileSize $size is there, don't upload: reply UPLOADED <its id> <its fileSize>.
2. Otherwise create_file with title '$name', parentId '$folder', contentMimeType
   'application/octet-stream', disableConversionToGoogleType true, and base64Content set to this
   file reference: sha256:${hash}:$fwd
3. Reply UPLOADED <id> <fileSize> from the result, or FAILED <one-line reason>.
4. Only after UPLOADED: search_files with query: parentId = '$folder' and mimeType != 'application/vnd.google-apps.folder'
   (every page of results). Add one line per file: FILE <id> <title>. Change nothing.
"@
    $r = Invoke-DriveConnector $prompt 'upload'
    Read-DriveConnectorUpload $r.Lines $size $r.Log
}

# Moves the given file ids from $from to $to. Returns how many moved.
function Move-DriveFilesViaConnector([string[]]$ids, [string]$from, [string]$to) {
    $ids = @($ids | Where-Object { $_ })
    if (-not $ids) { return 0 }
    $prompt = @"
Move these Google Drive files with the Drive tools, then reply with only one line.
For each file id below, call update_file giving only fileId and parentId '$to'. Call update_file straight away: no
other check is needed or available. Move no other file and change nothing else.
$($ids -join "`n")
Reply MOVED <how many>, or MOVE FAILED <one-line reason>.
"@
    $r = Invoke-DriveConnector $prompt 'move'
    $m = $r.Lines | Where-Object { $_ -match '^MOVED (\d+)' } | Select-Object -Last 1
    if (-not $m) { throw "the Drive connector didn't confirm the move. Log $($r.Log)." }
    $null = $m -match '^MOVED (\d+)'; [int]$Matches[1]
}
