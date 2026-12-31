# Gets a fresh long-lived token for the release watcher and stores it, encrypted for this Windows account only.
#
#   token
#
# 1. Runs `claude setup-token`: a browser opens, you approve, and the terminal prints the token.
# 2. Asks you to paste the token (nothing is shown as you paste). If the clipboard already holds one, it uses that.
# 3. Checks its shape, tests it against the API with one tiny call, and only then writes
#    ~/.app-pipeline/claude-watcher-token.dpapi (every project on this account shares it). A bad token never replaces a working one.
# Run it as your normal user, not elevated, or the file lands in another account's profile.
# Don't run `claude auth login` afterwards: it can invalidate the token.
#   Already have a token? Skip the sign-in:  token -SkipSignIn
param([switch]$SkipSignIn)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')
$file = (Get-Pipeline).TokenFile
New-Item -ItemType Directory -Force (Split-Path $file) | Out-Null

function Test-TokenShape([string]$t) { $t -match '^sk-ant-[A-Za-z0-9_\-]{20,}$' }

if ($SkipSignIn) {
    Write-Host "`nSkipping the sign-in: you already have a token. Paste it below.`n" -ForegroundColor Cyan
} else {
    Write-Host "`nStep 1 of 3: sign in. A browser opens; approve it, then come back here.`n" -ForegroundColor Cyan
    & claude setup-token
    if ($LASTEXITCODE -ne 0) { throw "claude setup-token failed (exit $LASTEXITCODE). Nothing was saved." }
}

# Steps 2 and 3 repeat until a token passes or you press Enter on an empty line to give up. A wrong paste costs nothing.
$token = $null; $first = $true
while ($true) {
    Write-Host "`nStep 2 of 3: the token." -ForegroundColor Cyan
    $candidate = $null
    if ($first) {
        $first = $false
        try { $clip = (Get-Clipboard -Raw -ErrorAction Stop); if ($clip) { $clip = ($clip -replace '\s', ''); if (Test-TokenShape $clip) { $candidate = $clip; Write-Host 'Using the token on your clipboard.' } } } catch {}
    }
    if (-not $candidate) {
        $sec = Read-Host -AsSecureString 'Paste the token, then press Enter (nothing is shown). Empty line gives up'
        $candidate = ([Net.NetworkCredential]::new('', $sec).Password -replace '\s', '')
        if (-not $candidate) { throw 'Gave up. Nothing was saved. Run it with -SkipSignIn to paste a token you already have.' }
    }
    if (-not (Test-TokenShape $candidate)) {
        Write-Host "That isn't a token: it should start with sk-ant- and be one unbroken string. Yours is $($candidate.Length) characters. Try again." -ForegroundColor Yellow
        continue
    }
    Write-Host "`nStep 3 of 3: testing it with one small call." -ForegroundColor Cyan
    $env:CLAUDE_CODE_OAUTH_TOKEN = $candidate
    try {
        $out = & claude -p 'Reply with the single word ok' --model haiku 2>&1 | Out-String
        $ok = ($LASTEXITCODE -eq 0)
    } finally { Remove-Item Env:CLAUDE_CODE_OAUTH_TOKEN -ErrorAction SilentlyContinue }
    if ($ok) { $token = $candidate; break }
    Write-Host "The token was rejected: $($out.Trim()). Try again." -ForegroundColor Yellow
}

if (Test-Path $file) { Copy-Item $file "$file.bak" -Force }
(ConvertTo-SecureString $token -AsPlainText -Force) | ConvertFrom-SecureString | Set-Content $file
$token = $null
Write-Host "`nSaved and tested: $file" -ForegroundColor Green
Get-Item $file | Select-Object FullName, LastWriteTime, Length | Format-List
Write-Host 'The release watcher uses it from its next run; no restart is needed.'
