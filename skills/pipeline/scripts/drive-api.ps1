# Google Drive through its own REST API, for the release watcher's uploads. A resumable upload has no size limit; the Drive
# connector's create_file refuses files over about 7.2 MB.
#
# Off unless drive.enabled is on. One-time setup, by the owner, never by the watcher or a worker:
#   1. A Google Cloud project with the Google Drive API on, an OAuth client of type "Desktop app", its JSON saved as
#      .pipeline/secrets/drive-oauth-client.json, and the consent screen's publishing status "In production" (in
#      "Testing" Google expires the sign-in after 7 days).
#   2. drive connect    signs in in the browser, once
#   3. drive folders    makes the two folders, for the scope below, and notes their ids in .pipeline/local.json
#   4. drive check      lists the builds folder
#
# The scope is drive.file by default: the sign-in reaches only the files and folders this client made, so a script gone
# wrong can't touch anything else in the account. drive.scope "full" is for folders made some other way, and lets the
# script reach the whole Drive: use it only if the owner says so.
# The refresh token is kept DPAPI-encrypted for this Windows user in .pipeline/secrets (gitignored, like all of .pipeline).
# Dot-source this file for the functions, with $Pipe set; run it with a verb for the setup.
param([string]$Verb)
if (-not $Pipe) { . (Join-Path $PSScriptRoot 'common.ps1'); $Pipe = Get-Pipeline }

$script:DriveSecrets = Join-Path $Pipe.Dir 'secrets'
$script:DriveClientFile = Join-Path $script:DriveSecrets 'drive-oauth-client.json'
$script:DriveTokenFile = Join-Path $script:DriveSecrets 'drive-token.dpapi'
$script:DriveScope = if ($Pipe.Settings.drive.scope -eq 'full') { 'https://www.googleapis.com/auth/drive' } else { 'https://www.googleapis.com/auth/drive.file' }
$script:DriveAccess = $null

function Get-DriveClient {
    if (-not (Test-Path $script:DriveClientFile)) { throw "No Drive OAuth client at $script:DriveClientFile." }
    $j = Get-Content $script:DriveClientFile -Raw | ConvertFrom-Json
    $c = if ($j.installed) { $j.installed } else { $j }
    if (-not $c.client_id -or -not $c.client_secret) { throw "$script:DriveClientFile has no client_id and client_secret: download the Desktop app client's JSON." }
    $c
}

function Test-DriveConnected { (Test-Path $script:DriveClientFile) -and (Test-Path $script:DriveTokenFile) }

# The browser sign-in, with PKCE and a loopback redirect. Run by the owner; never by the watcher.
function Connect-Drive {
    Add-Type -AssemblyName System.Web
    $c = Get-DriveClient
    $l = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0); $l.Start(); $port = $l.LocalEndpoint.Port; $l.Stop()
    $redirect = "http://127.0.0.1:$port/"
    $bytes = [byte[]]::new(32); [Security.Cryptography.RandomNumberGenerator]::Fill($bytes)
    $b64u = { param($b) [Convert]::ToBase64String($b).TrimEnd('=').Replace('+', '-').Replace('/', '_') }
    $verifier = & $b64u $bytes
    $challenge = & $b64u ([Security.Cryptography.SHA256]::HashData([Text.Encoding]::ASCII.GetBytes($verifier)))
    $stateBytes = [byte[]]::new(16); [Security.Cryptography.RandomNumberGenerator]::Fill($stateBytes); $st = & $b64u $stateBytes
    $q = @{ client_id = $c.client_id; redirect_uri = $redirect; response_type = 'code'; scope = $script:DriveScope
        code_challenge = $challenge; code_challenge_method = 'S256'; access_type = 'offline'; prompt = 'consent'; state = $st }
    $url = 'https://accounts.google.com/o/oauth2/v2/auth?' + (($q.GetEnumerator() | ForEach-Object { "$($_.Key)=$([Uri]::EscapeDataString($_.Value))" }) -join '&')
    $http = [Net.HttpListener]::new(); $http.Prefixes.Add($redirect); $http.Start()
    try {
        Write-Host "Sign in to Google in the browser with the account the files should go to. If no browser opens:`n$url"
        Start-Process $url
        $ctx = $http.GetContext()
        $p = [Web.HttpUtility]::ParseQueryString($ctx.Request.Url.Query)
        $body = [Text.Encoding]::UTF8.GetBytes('<p>The release watcher can reach Drive now. You can close this tab.</p>')
        $ctx.Response.ContentType = 'text/html'; $ctx.Response.OutputStream.Write($body, 0, $body.Length); $ctx.Response.Close()
    } finally { $http.Stop() }
    if ($p['error']) { throw "Google said: $($p['error'])" }
    if ($p['state'] -ne $st) { throw 'The sign-in answer did not match this request; nothing kept.' }
    $t = Invoke-RestMethod -Method Post -Uri 'https://oauth2.googleapis.com/token' -Body @{
        code = $p['code']; client_id = $c.client_id; client_secret = $c.client_secret; redirect_uri = $redirect
        grant_type = 'authorization_code'; code_verifier = $verifier }
    if (-not $t.refresh_token) { throw 'Google gave no refresh token; run connect again.' }
    New-Item -ItemType Directory -Force $script:DriveSecrets | Out-Null
    ConvertTo-SecureString $t.refresh_token -AsPlainText -Force | ConvertFrom-SecureString | Set-Content $script:DriveTokenFile
    $script:DriveAccess = @{ Token = $t.access_token; Until = (Get-Date).AddSeconds([int]$t.expires_in - 60) }
    Write-Host "Connected. The token is in $script:DriveTokenFile."
}

function Get-DriveAccessToken {
    if ($script:DriveAccess -and (Get-Date) -lt $script:DriveAccess.Until) { return $script:DriveAccess.Token }
    if (-not (Test-Path $script:DriveTokenFile)) { throw "Drive isn't connected: run the pipeline's: drive connect" }
    $c = Get-DriveClient
    $sealed = (Get-Content $script:DriveTokenFile -Raw).Trim() | ConvertTo-SecureString
    $refresh = [Net.NetworkCredential]::new('', $sealed).Password
    try {
        $t = Invoke-RestMethod -Method Post -Uri 'https://oauth2.googleapis.com/token' -Body @{
            client_id = $c.client_id; client_secret = $c.client_secret; refresh_token = $refresh; grant_type = 'refresh_token' }
    } catch { throw "Drive sign-in refused ($($_.Exception.Message)); run drive connect again." }
    $script:DriveAccess = @{ Token = $t.access_token; Until = (Get-Date).AddSeconds([int]$t.expires_in - 60) }
    $t.access_token
}

function Invoke-Drive([string]$Method, [string]$Uri, $Body) {
    $h = @{ Authorization = "Bearer $(Get-DriveAccessToken)" }
    if ($null -ne $Body) { Invoke-RestMethod -Method $Method -Uri $Uri -Headers $h -ContentType 'application/json; charset=utf-8' -Body ($Body | ConvertTo-Json -Compress) }
    else { Invoke-RestMethod -Method $Method -Uri $Uri -Headers $h }
}

# Every file (not folder, not trashed) directly in a folder: id, name, size, md5Checksum.
function Get-DriveFiles([string]$folder) {
    $q = [Uri]::EscapeDataString("'$folder' in parents and trashed = false and mimeType != 'application/vnd.google-apps.folder'")
    $all = @(); $page = $null
    do {
        $u = "https://www.googleapis.com/drive/v3/files?q=$q&pageSize=1000&supportsAllDrives=true&includeItemsFromAllDrives=true&fields=nextPageToken,files(id,name,size,md5Checksum)"
        if ($page) { $u += "&pageToken=$([Uri]::EscapeDataString($page))" }
        $r = Invoke-Drive GET $u
        $all += @($r.files); $page = $r.nextPageToken
    } while ($page)
    $all
}

# Puts one file in a folder under $name, by a resumable upload, unless the same bytes are already there under that
# name. Returns @{ Id; Size; Existing }; throws when Drive's copy doesn't match the file byte for byte.
function Send-DriveFile([string]$path, [string]$name, [string]$folder, [string]$mime = 'application/octet-stream') {
    $size = (Get-Item $path).Length
    $md5 = (Get-FileHash $path -Algorithm MD5).Hash.ToLower()
    $same = @(Get-DriveFiles $folder | Where-Object { $_.name -eq $name -and $_.md5Checksum -eq $md5 })[0]
    if ($same) { return @{ Id = $same.id; Size = [long]$same.size; Existing = $true } }
    $h = @{ Authorization = "Bearer $(Get-DriveAccessToken)"; 'X-Upload-Content-Type' = $mime; 'X-Upload-Content-Length' = "$size" }
    $meta = @{ name = $name; parents = @($folder); mimeType = $mime } | ConvertTo-Json -Compress
    $start = Invoke-WebRequest -Method Post -Headers $h -ContentType 'application/json; charset=utf-8' -Body $meta `
        -Uri 'https://www.googleapis.com/upload/drive/v3/files?uploadType=resumable&supportsAllDrives=true'
    $session = "$($start.Headers['Location'])"
    if (-not $session) { throw 'Drive gave no upload session.' }
    $r = Invoke-RestMethod -Method Put -Uri "$session&fields=id,name,size,md5Checksum" -ContentType $mime -InFile $path `
        -Headers @{ Authorization = "Bearer $(Get-DriveAccessToken)" }
    if ([long]$r.size -ne $size -or $r.md5Checksum -ne $md5) { throw "Drive's copy of $name doesn't match ($($r.size) bytes, md5 $($r.md5Checksum))." }
    @{ Id = $r.id; Size = [long]$r.size; Existing = $false }
}

# Moves files from one folder to another, changing nothing else. Returns how many moved.
function Move-DriveFiles([string[]]$ids, [string]$from, [string]$to) {
    $n = 0
    foreach ($id in $ids) {
        Invoke-Drive PATCH "https://www.googleapis.com/drive/v3/files/$($id)?addParents=$to&removeParents=$from&supportsAllDrives=true&fields=id" @{} | Out-Null
        $n++
    }
    $n
}

# Makes the builds folder and its "Older releases" folder, so a drive.file sign-in can reach them.
function New-DriveFolders {
    $mime = 'application/vnd.google-apps.folder'
    $top = Invoke-Drive POST 'https://www.googleapis.com/drive/v3/files?fields=id' @{ name = "$($Pipe.Name) builds"; mimeType = $mime }
    $older = Invoke-Drive POST 'https://www.googleapis.com/drive/v3/files?fields=id' @{ name = 'Older releases'; mimeType = $mime; parents = @($top.id) }
    $file = Join-Path $Pipe.Dir 'local.json'
    Save-Json $file (Merge-Settings (Read-Map $file) @{ drive = @{ builds = $top.id; older = $older.id } })
    Write-Host "Made '$($Pipe.Name) builds' and its 'Older releases'. Their ids are in $file."
}

if ($Verb) { $ErrorActionPreference = 'Stop' }
switch ($Verb) {
    'connect' { Connect-Drive }
    'folders' { if ($Pipe.Settings.drive.builds) { throw 'This project already has its Drive folders (drive.builds).' }; New-DriveFolders }
    'check' {
        if (-not $Pipe.Settings.drive.builds) { throw 'No Drive folder yet: run drive folders.' }
        $f = @(Get-DriveFiles $Pipe.Settings.drive.builds)
        Write-Host "Drive works: the builds folder has $($f.Count) file(s)."
        $f | Sort-Object name | ForEach-Object { Write-Host "  $($_.name)  $($_.size)" }
    }
    '' { }
    default { throw "Unknown verb '$Verb': connect, folders or check." }
}
