# MoneyBall ASX Research Terminal - local data proxy (pure PowerShell, no dependencies)
# Serves the static UI and proxies live ASX quotes from Yahoo Finance, which has the
# data but sends no CORS headers. No API key required.
#
#   Run:  powershell -ExecutionPolicy Bypass -File server.ps1
#   Then open http://localhost:8787  (server opens it for you automatically)

param([switch]$NoBrowser, [int]$Port = 8787)

[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$ErrorActionPreference = 'Stop'

$Root  = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
$UA    = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124 Safari/537.36'
$Yahoo = 'https://query1.finance.yahoo.com/v8/finance/chart/'

# ---- tiny TTL cache (avoids hammering Yahoo) ----
$script:Cache = @{}
function Get-Cached($key, $ttl) {
  if ($script:Cache.ContainsKey($key)) {
    $e = $script:Cache[$key]
    if (((Get-Date) - $e.Time).TotalSeconds -lt $ttl) { return $e.Value }
  }
  return $null
}
function Set-Cached($key, $value) {
  $script:Cache[$key] = [pscustomobject]@{ Time = (Get-Date); Value = $value }
}

function Get-Chart($symbol, $range, $interval) {
  $key = "$symbol|$range|$interval"
  $c = Get-Cached $key 20
  if ($c) { return $c }
  $url = "$Yahoo$([uri]::EscapeDataString($symbol))?range=$range&interval=$interval"
  $resp = Invoke-WebRequest -Uri $url -UseBasicParsing -Headers @{ 'User-Agent' = $UA } -TimeoutSec 15
  Set-Cached $key $resp.Content
  return $resp.Content
}

function Get-CompactQuote($symbol) {
  $key = "cq|$symbol"
  $c = Get-Cached $key 30
  if ($c) { return $c }
  try {
    $json  = Get-Chart $symbol '1d' '1d' | ConvertFrom-Json
    $m     = $json.chart.result[0].meta
    $price = $m.regularMarketPrice
    $prev  = if ($m.chartPreviousClose) { $m.chartPreviousClose } else { $m.previousClose }
    $chg = $null; $pct = $null
    if ($null -ne $price -and $prev) { $chg = $price - $prev; $pct = $chg / $prev * 100 }
    $q = [pscustomobject]@{ symbol=$symbol; price=$price; prevClose=$prev; chg=$chg; pct=$pct; currency=$m.currency }
  } catch {
    $q = [pscustomobject]@{ symbol=$symbol; error=$true }
  }
  Set-Cached $key $q
  return $q
}

# Tracked ASX universe for the movers board (mirrors worker.js).
$Universe = @(
  "BHP","CBA","CSL","NAB","WBC","ANZ","WES","WOW","MQG","TLS",
  "FMG","RIO","WDS","GMG","TCL","STO","COL","QAN","ALL","REA",
  "XRO","JBH","ORG","SUN","QBE","RMD","S32","AMC","BXB","MIN",
  "PLS","NST","ASX","CPU","COH","FLT","WTC","SHL","SCG","IAG"
) | ForEach-Object { "$_.AX" }

function Get-Movers {
  $c = Get-Cached "movers" 60
  if ($c) { return $c }
  $quotes = foreach ($s in $Universe) { Get-CompactQuote $s }
  $valid  = @($quotes | Where-Object { -not $_.error -and $null -ne $_.pct })
  $gainers = @($valid | Sort-Object -Property pct -Descending | Select-Object -First 10)
  $losers  = @($valid | Sort-Object -Property pct | Select-Object -First 10)
  $res = [pscustomobject]@{
    universe = $valid.Count
    asOf     = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
    gainers  = $gainers
    losers   = $losers
  }
  Set-Cached "movers" $res
  return $res
}

# ---- HTTP responses ----
function Send-Bytes($ctx, $code, $bytes, $ctype) {
  $ctx.Response.StatusCode = $code
  $ctx.Response.ContentType = $ctype
  try { $ctx.Response.Headers['Access-Control-Allow-Origin'] = '*' } catch {}
  $ctx.Response.ContentLength64 = $bytes.Length
  $ctx.Response.OutputStream.Write($bytes, 0, $bytes.Length)
  $ctx.Response.OutputStream.Close()
}
function Send-Text($ctx, $code, $text, $ctype) {
  Send-Bytes $ctx $code ([Text.Encoding]::UTF8.GetBytes([string]$text)) $ctype
}

$ctypes = @{
  '.html'='text/html; charset=utf-8'; '.css'='text/css'; '.js'='application/javascript';
  '.json'='application/json'; '.ico'='image/x-icon'; '.svg'='image/svg+xml'
}

# ---- start listener ----
$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add("http://localhost:$Port/")
try {
  $listener.Start()
} catch {
  Write-Host "ERROR: could not bind http://localhost:$Port/  ($($_.Exception.Message))" -ForegroundColor Red
  Write-Host "The port may already be in use. Try a different one:  -Port 8788" -ForegroundColor Yellow
  exit 1
}
Write-Host ""
Write-Host "  MoneyBall - ASX Market Research Terminal" -ForegroundColor Cyan
Write-Host "  Live data proxy running at  http://localhost:$Port/" -ForegroundColor Green
Write-Host "  Press Ctrl+C in this window to stop." -ForegroundColor DarkGray
Write-Host ""
if (-not $NoBrowser) { try { Start-Process "http://localhost:$Port/" } catch {} }

while ($listener.IsListening) {
  $ctx = $listener.GetContext()
  try {
    $path = $ctx.Request.Url.AbsolutePath
    $q    = $ctx.Request.QueryString

    if ($path -eq '/api/chart') {
      $symbol   = if ($q['symbol'])   { $q['symbol'] }   else { 'BHP.AX' }
      $range    = if ($q['range'])    { $q['range'] }    else { '1d' }
      $interval = if ($q['interval']) { $q['interval'] } else { '5m' }
      Send-Text $ctx 200 (Get-Chart $symbol $range $interval) 'application/json'
    }
    elseif ($path -eq '/api/tape') {
      $symbols = @()
      if ($q['symbols']) { $symbols = $q['symbols'].Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ } }
      $out = @(foreach ($s in $symbols) { Get-CompactQuote $s })
      Send-Text $ctx 200 (ConvertTo-Json $out -Depth 5 -Compress) 'application/json'
    }
    elseif ($path -eq '/api/movers') {
      Send-Text $ctx 200 (ConvertTo-Json (Get-Movers) -Depth 6 -Compress) 'application/json'
    }
    else {
      $rel = $path.TrimStart('/')
      if ([string]::IsNullOrEmpty($rel)) { $rel = 'index.html' }
      $full = [IO.Path]::GetFullPath((Join-Path $Root $rel))
      if ($full.StartsWith($Root) -and (Test-Path $full -PathType Leaf)) {
        $ext = [IO.Path]::GetExtension($full).ToLower()
        $ct  = if ($ctypes.ContainsKey($ext)) { $ctypes[$ext] } else { 'application/octet-stream' }
        Send-Bytes $ctx 200 ([IO.File]::ReadAllBytes($full)) $ct
      } else {
        Send-Text $ctx 404 'Not found' 'text/plain'
      }
    }
  } catch {
    $msg = ($_.Exception.Message -replace '"', "'")
    try { Send-Text $ctx 502 "{""error"":""$msg""}" 'application/json' } catch {}
  }
}
