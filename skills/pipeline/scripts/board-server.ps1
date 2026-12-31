# Serves the dashboard on this computer only: http://127.0.0.1:<port>/<key>/. A viewer that shows a local file as a frozen copy
# can't refresh it, so the watcher serves the same two files. Loopback only, and the random key keeps out other accounts
# and web pages. It runs as a thread of the watcher, so it answers during a run and ends with the watcher.
param([int]$port, [string]$key, [string]$dir)
$ErrorActionPreference = 'Stop'
$listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, $port); $listener.ExclusiveAddressUse = $true; $listener.Start()
$files = @{ "/$key/" = 'board.html', 'text/html'; "/$key/board.html" = 'board.html', 'text/html'; "/$key/board-data.js" = 'board-data.js', 'text/javascript' }
$waiting = [Collections.Generic.List[object]]::new()   # connected, but nothing asked yet: browsers open spare connections
while ($true) {
    while ($listener.Pending()) { $waiting.Add(@{ Client = $listener.AcceptTcpClient(); Since = [datetime]::UtcNow }) }
    $next = $null
    foreach ($w in @($waiting)) {
        if ($w.Client.Available) { $next = $w; break }
        if (([datetime]::UtcNow - $w.Since).TotalSeconds -gt 20) { $w.Client.Dispose(); $null = $waiting.Remove($w) }
    }
    if (-not $next) { Start-Sleep -Milliseconds 50; continue }
    $client = $next.Client; $null = $waiting.Remove($next)
    try {
        $client.ReceiveTimeout = 2000; $client.SendTimeout = 2000
        $stream = $client.GetStream(); $reader = [IO.StreamReader]::new($stream)
        $request = $reader.ReadLine(); $headers = @{}
        for ($n = 0; $n -lt 100 -and ($line = $reader.ReadLine()); $n++) { if ($line -match '^([^:]+):\s*(.*)$') { $headers[$Matches[1].ToLowerInvariant()] = $Matches[2] } }
        $path = if ($request -match '^GET ([^ ?]+)') { $Matches[1] }
        $file = if ($path) { $files[$path] }
        $body = [byte[]]@(); $status = '404 Not Found'; $type = 'text/plain'
        if ($file) {
            for ($try = 0; $try -lt 5; $try++) { try { $body = [IO.File]::ReadAllBytes("$dir/$($file[0])"); $status = '200 OK'; $type = $file[1]; break } catch { Start-Sleep -Milliseconds 50 } }   # being replaced
        }
        # The one thing the page can ask for: which release a change goes in. Only from the page itself (the key, and
        # its own origin), and only written down here: the watcher checks it before anything changes.
        if ($request -match '^POST ([^ ?]+)' -and $Matches[1] -ceq "/$key/pin") {
            $len = 0; $null = [int]::TryParse([string]$headers['content-length'], [ref]$len); $status = '403 Forbidden'
            if ($headers['origin'] -eq "http://127.0.0.1:$port" -and $headers['content-type'] -like 'application/json*' -and $len -gt 0 -and $len -le 1000) {
                $chars = [char[]]::new($len); $got = 0
                while ($got -lt $len -and ($r = $reader.Read($chars, $got, $len - $got))) { $got += $r }
                $to = "$dir/state/pin-requests/$([datetime]::UtcNow.Ticks)"
                [IO.File]::WriteAllText("$to.tmp", [string]::new($chars, 0, $got)); [IO.File]::Move("$to.tmp", "$to.json"); $status = '202 Accepted'
            }
        }
        $head = [Text.Encoding]::ASCII.GetBytes("HTTP/1.1 $status`r`nContent-Type: $type; charset=utf-8`r`nContent-Length: $($body.Length)`r`nCache-Control: no-store`r`nReferrer-Policy: no-referrer`r`nCross-Origin-Resource-Policy: same-origin`r`nX-Frame-Options: DENY`r`nConnection: close`r`n`r`n")
        $stream.Write($head, 0, $head.Length); $stream.Write($body, 0, $body.Length); $stream.Flush()
    } catch {} finally { $client.Dispose() }
}
