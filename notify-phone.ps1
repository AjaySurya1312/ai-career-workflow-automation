param(
  [Parameter(Mandatory = $true)][string]$Title,
  [Parameter(Mandatory = $true)][string]$Message,
  [string]$Priority = "default",
  [string]$Tags = "briefcase",
  [string]$ClickUrl = ""
)

$configPath = Join-Path $PSScriptRoot "notify-config.txt"
if (-not (Test-Path $configPath)) {
  Write-Error "Missing notify-config.txt in $PSScriptRoot"
  exit 1
}

$topic = ""
foreach ($line in (Get-Content $configPath)) {
  $trimmed = $line.Trim()
  if ([string]::IsNullOrWhiteSpace($trimmed) -or $trimmed.StartsWith("#")) { continue }
  if ($trimmed -match '^ALERT_TOPIC=(.+)$') {
    $topic = $Matches[1].Trim()
    break
  }
  if ($trimmed -notmatch '=' -and [string]::IsNullOrWhiteSpace($topic)) {
    $topic = $trimmed
  }
}

if ([string]::IsNullOrWhiteSpace($topic)) {
  Write-Error "ALERT_TOPIC not found in notify-config.txt"
  exit 1
}

# Keep HTTP headers single-line safe
$safeTitle = ($Title -replace '[\r\n]+', ' ').Trim()
if ($safeTitle.Length -gt 120) { $safeTitle = $safeTitle.Substring(0, 120) }

$headers = @{
  "Title"    = $safeTitle
  "Priority" = $Priority
  "Tags"     = $Tags
}
if (-not [string]::IsNullOrWhiteSpace($ClickUrl)) {
  $headers["Click"] = ($ClickUrl -replace '[\r\n]+', '').Trim()
}

Invoke-RestMethod -Method Post -Uri "https://ntfy.sh/$topic" -Headers $headers -Body $Message -ContentType "text/plain; charset=utf-8" -TimeoutSec 15 | Out-Null
Write-Host "Notification sent to alert topic."
