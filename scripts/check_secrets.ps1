param(
  [string[]]$ExtraPatterns = @()
)

$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
$files = Get-ChildItem -LiteralPath $repoRoot -Recurse -File | Where-Object {
  $_.FullName -notmatch '[\\/]\.git([\\/]|$)'
}

$forbiddenPatterns = @(
  @{ Name = 'Google API Key'; Regex = 'AIza[0-9A-Za-z_-]{20,}' },
  @{ Name = 'AQ Key'; Regex = 'AQ\.[0-9A-Za-z_-]{20,}' },
  @{ Name = 'JWT Token'; Regex = 'eyJ[0-9A-Za-z_-]{10,}\.[0-9A-Za-z_-]{10,}' },
  @{ Name = 'Telegram Bot Token'; Regex = '\b\d{8,11}:[A-Za-z0-9_-]{30,}\b' },
  @{ Name = 'Shadowsocks URI'; Regex = 'ss://[A-Za-z0-9+/=_-]+' },
  @{ Name = 'Supabase Secret Key'; Regex = 'sb_secret_[A-Za-z0-9_-]{20,}' },
  @{ Name = 'Supabase Publishable Key'; Regex = 'sb_publishable_[A-Za-z0-9_-]{20,}' },
  @{ Name = 'Private Key Block'; Regex = '-----BEGIN [A-Z ]*PRIVATE KEY-----' },
  @{ Name = 'Real Supabase URL'; Regex = 'https://[a-z0-9]{15,30}\.supabase\.co' },
  @{ Name = 'Local Home Path'; Regex = '(?:[A-Z]:\\Users\\|/Users/|/home/(?!node(?:/|$)))[A-Za-z0-9._-]+' }
)

foreach ($ep in $ExtraPatterns) {
  if (-not [string]::IsNullOrWhiteSpace($ep)) {
    $forbiddenPatterns += @{ Name = 'Extra Pattern'; Regex = $ep }
  }
}

$allowedIps = @('127.0.0.1', '0.0.0.0')
$findings = @()

foreach ($f in $files) {
  $rel = $f.FullName.Substring($repoRoot.Length).TrimStart('\', '/')
  $content = Get-Content -LiteralPath $f.FullName -Raw -Encoding UTF8
  if ($null -eq $content) { continue }

  foreach ($p in $forbiddenPatterns) {
    if ($f.FullName -eq $PSCommandPath -and $p.Name -eq 'Extra Pattern') { continue }
    $matches = [regex]::Matches($content, $p.Regex)
    foreach ($m in $matches) {
      # Ignore regex definition lines inside check_secrets.ps1 itself
      if ($f.FullName -eq $PSCommandPath -and $m.Value -match '\[|\]|\\b|\\d') { continue }
      $findings += [pscustomobject]@{
        File    = $rel
        Rule    = $p.Name
        Snippet = $m.Value
      }
    }
  }

  $ipMatches = [regex]::Matches($content, '(?<![\d.])\b(?:(?:25[0-5]|2[0-4]\d|1?\d?\d)\.){3}(?:25[0-5]|2[0-4]\d|1?\d?\d)\b(?![\d.])')
  foreach ($m in $ipMatches) {
    $ip = $m.Value
    if ($ip -notin $allowedIps -and $ip -notmatch '^(10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)') {
      $findings += [pscustomobject]@{
        File    = $rel
        Rule    = 'Unexpected Public IPv4'
        Snippet = $ip
      }
    }
  }
}

Write-Output ("Scanned files: " + $files.Count)
if ($findings.Count -gt 0) {
  $findings | Format-Table -AutoSize
  throw "SECRET / PRIVATE DATA SCAN FAILED! Found $($findings.Count) match(es)."
}

Write-Output "ALL CLEAN: $($files.Count) files scanned, 0 matches found."
exit 0
