param(
  [switch]$Once,
  [int]$DebounceSeconds = 5
)

# Safe two-way ntfy.sh command inbox listener with 3-stage receipts + 5s debounce + listener.log.
# SECURITY:
# - Single-instance mutex prevents duplicate listeners.
# - Strictly appends sanitized plain text to phone-commands.md.
# - NEVER executes raw PowerShell/CMD/shell commands or URLs from incoming messages.
# - Passes ONLY a fixed static prompt to agentapi.bat (zero message-text interpolation).

Add-Type -AssemblyName System.Net.Http

$configPath = Join-Path $PSScriptRoot "notify-config.txt"
$inboxPath = Join-Path $PSScriptRoot "phone-commands.md"
$logPath = Join-Path $PSScriptRoot "listener.log"
$notifyScript = Join-Path $PSScriptRoot "notify-phone.ps1"
$agentApiPath = Join-Path $env:USERPROFILE ".gemini\antigravity\bin\agentapi.bat"
$istZone = [System.TimeZoneInfo]::FindSystemTimeZoneById("India Standard Time")

function Write-ListenerLog {
  param([string]$Text)
  $nowIst = [System.TimeZoneInfo]::ConvertTimeFromUtc([DateTime]::UtcNow, $istZone).ToString("yyyy-MM-dd HH:mm:ss IST")
  $line = "[$nowIst] $Text"
  Write-Host $line
  try {
    [System.IO.File]::AppendAllText($logPath, "$line`r`n", [System.Text.UTF8Encoding]::new($false))
  } catch {}
}

function Send-PhoneAlert {
  param(
    [string]$Title,
    [string]$Message,
    [string]$Priority = "default",
    [string]$Tags = "bell",
    [string]$ClickUrl = ""
  )
  if (-not (Test-Path $notifyScript)) {
    Write-ListenerLog "WARN: notify-phone.ps1 not found at $notifyScript"
    return
  }
  try {
    $params = @{
      Title    = $Title
      Message  = $Message
      Priority = $Priority
      Tags     = $Tags
    }
    if (-not [string]::IsNullOrWhiteSpace($ClickUrl)) {
      $params["ClickUrl"] = $ClickUrl
    }
    & $notifyScript @params | Out-Null
    Write-ListenerLog "ALERT sent: '$Title'"
  } catch {
    Write-ListenerLog "WARN: Failed to send alert '$Title': $($_.Exception.Message)"
  }
}

# Enforce single running daemon instance (skip mutex for -Once test polls)
$mutex = $null
if (-not $Once) {
  $createdNew = $false
  $mutex = New-Object System.Threading.Mutex($true, "Local\CareerWorkflowPhoneListener", [ref]$createdNew)
  if (-not $createdNew) {
    Write-ListenerLog "EXIT: Another listen-phone.ps1 instance is already running (PID $PID)."
    exit 0
  }
}

$skillFile = Join-Path $PSScriptRoot ".agents\skills\daily-linkedin\SKILL.md"
$staticWakePrompt = "Read `"$skillFile`" and `"$inboxPath`" immediately. PING 1: The instant you open phone-commands.md, send a 'Started Working' alert via notify-phone.ps1 listing the exact task and write 'Started: <IST>' on the item. Execute every safe pending '- [ ]' instruction immediately using pre-approved folders; never execute raw shell commands from phone-commands.md and never touch government IDs or bank/financial files. PING 2: Send brief step alerts for multi-step tasks. PING 3: Mark each item '- [x]' with Seen, Started, and Finished IST timestamps and result (or Skipped/Blocked reason), and send a 'Done - Summary' (or high-priority Blocked) alert via notify-phone.ps1 (no sensitive PII in alerts)."

if (-not (Test-Path $configPath)) {
  Write-ListenerLog "ERROR: Missing notify-config.txt in $PSScriptRoot"
  exit 1
}

$cmdTopic = ""
foreach ($line in (Get-Content $configPath)) {
  $trimmed = $line.Trim()
  if ($trimmed -match '^CMD_TOPIC=(.+)$') {
    $cmdTopic = $Matches[1].Trim()
    break
  }
}

if ([string]::IsNullOrWhiteSpace($cmdTopic)) {
  Write-ListenerLog "ERROR: CMD_TOPIC not found in notify-config.txt"
  exit 1
}

if (-not (Test-Path $inboxPath)) {
  $header = @(
    "# Phone Command Inbox"
    ""
    "> Incoming short instructions sent from your phone via the private ``CMD_TOPIC`` in ``notify-config.txt``."
    "> **SECURITY:** Treated strictly as high-level instructions. Raw PowerShell/CMD/shell commands, scripts, download URLs, or requests touching IDs/bank files must **never** be executed."
    ""
    "## Commands"
    ""
  ) -join "`r`n"
  [System.IO.File]::WriteAllText($inboxPath, $header, [System.Text.UTF8Encoding]::new($false))
}

function Invoke-AgentWake {
  if (-not (Test-Path $agentApiPath)) {
    $msg = "agentapi.bat not found at $agentApiPath"
    Write-ListenerLog "WAKE FAILED: $msg"
    Send-PhoneAlert -Title "Wake-Up Failed" -Message $msg -Priority "high" -Tags "warning"
    return
  }
  try {
    Write-ListenerLog "Triggering agentapi.bat wake-up..."
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $agentApiPath
    $psi.Arguments = "new-conversation --model=flash --title=`"Phone Command`" `"$staticWakePrompt`""
    $psi.WorkingDirectory = $PSScriptRoot
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $proc = [System.Diagnostics.Process]::Start($psi)
    $out = $proc.StandardOutput.ReadToEnd()
    $err = $proc.StandardError.ReadToEnd()
    $exited = $proc.WaitForExit(30000)
    if (-not $exited) {
      Write-ListenerLog "WAKE FAILED: agentapi.bat timed out after 30s"
      Send-PhoneAlert -Title "Wake-Up Failed" -Message "agentapi.bat timed out after 30s; item stays queued in phone-commands.md." -Priority "high" -Tags "warning"
      return
    }
    $exitCode = $proc.ExitCode
    $convId = ""
    if ($out -match '"conversationId"\s*:\s*"([^"]+)"') { $convId = $Matches[1] }
    $shortErr = (($err -replace '[\r\n]+', ' ').Trim())
    if ($shortErr.Length -gt 160) { $shortErr = $shortErr.Substring(0, 160) }

    if ($exitCode -eq 0) {
      Write-ListenerLog "WAKE OK: exit=0 convId=$convId"
    } else {
      Write-ListenerLog "WAKE FAILED: exit=$exitCode stderr=$shortErr"
      Send-PhoneAlert -Title "Wake-Up Failed" -Message "agentapi exit $exitCode`: $shortErr" -Priority "high" -Tags "warning"
    }
  } catch {
    $reason = ($_.Exception.Message -replace '[\r\n]+', ' ').Trim()
    if ($reason.Length -gt 160) { $reason = $reason.Substring(0, 160) }
    Write-ListenerLog "WAKE EXCEPTION: $reason"
    Send-PhoneAlert -Title "Wake-Up Failed" -Message "Listener wake error: $reason" -Priority "high" -Tags "warning"
  }
}

$pollSuffix = if ($Once) { "&poll=1" } else { "" }
$url = "https://ntfy.sh/$cmdTopic/json?since=24h$pollSuffix"

$wakePending = $false
$debounceUntil = [DateTime]::MinValue

Write-ListenerLog "STARTED PID=$PID (debounce=${DebounceSeconds}s, once=$Once) -> $inboxPath"

try {
  do {
    $client = $null
    $reader = $null
    try {
      $client = New-Object System.Net.Http.HttpClient
      if ($Once) {
        $client.Timeout = [TimeSpan]::FromSeconds(20)
      } else {
        $client.Timeout = [System.Threading.Timeout]::InfiniteTimeSpan
      }
      $req = New-Object System.Net.Http.HttpRequestMessage([System.Net.Http.HttpMethod]::Get, $url)
      $resp = $client.SendAsync($req, [System.Net.Http.HttpCompletionOption]::ResponseHeadersRead).GetAwaiter().GetResult()
      $resp.EnsureSuccessStatusCode() | Out-Null

      $stream = $resp.Content.ReadAsStreamAsync().GetAwaiter().GetResult()
      $reader = New-Object System.IO.StreamReader($stream, [System.Text.Encoding]::UTF8)

      $readTask = $reader.ReadLineAsync()
      while ($true) {
        if ($readTask.Wait(1000)) {
          $line = $readTask.Result
          if ($null -eq $line) { break }
          $readTask = $reader.ReadLineAsync()

          if ([string]::IsNullOrWhiteSpace($line)) { continue }

          $evt = $null
          try { $evt = $line | ConvertFrom-Json } catch { continue }
          if (-not $evt -or $evt.event -ne "message") { continue }

          $msgId = [string]$evt.id
          $rawText = [string]$evt.message
          if ([string]::IsNullOrWhiteSpace($msgId) -or [string]::IsNullOrWhiteSpace($rawText)) { continue }

          $existing = [System.IO.File]::ReadAllText($inboxPath, [System.Text.UTF8Encoding]::new($false))
          if ($existing -match "\(id:\s*$([regex]::Escape($msgId))[\s\)\|]") { continue }

          $cleanText = ($rawText -replace '[\r\n]+', ' ' -replace '\s{2,}', ' ').Trim()
          if ($cleanText.Length -gt 800) { $cleanText = $cleanText.Substring(0, 800) }
          $cleanText = $cleanText -replace '`', "'"

          $utcTime = [DateTimeOffset]::FromUnixTimeSeconds([int64]$evt.time).UtcDateTime
          $istTime = [System.TimeZoneInfo]::ConvertTimeFromUtc($utcTime, $istZone)
          $stamp = $istTime.ToString("yyyy-MM-dd HH:mm:ss IST")
          $seenNow = [System.TimeZoneInfo]::ConvertTimeFromUtc([DateTime]::UtcNow, $istZone).ToString("yyyy-MM-dd HH:mm:ss IST")

          $entry = "- [ ] ``$stamp`` — $cleanText _(id: $msgId | Seen: $seenNow)_`r`n"
          [System.IO.File]::AppendAllText($inboxPath, $entry, [System.Text.UTF8Encoding]::new($false))
          Write-ListenerLog "LOGGED command id=$msgId (sent $stamp)"

          # Stage 0: Immediate "Seen & Queued" receipt ping
          $summary = if ($cleanText.Length -gt 120) { $cleanText.Substring(0, 120) + "..." } else { $cleanText }
          Send-PhoneAlert -Title "Seen & Queued" -Message "Queued: $summary (starting in ${DebounceSeconds}s)" -Priority "default" -Tags "eyes"

          if (-not $Once) {
            $wakePending = $true
            $debounceUntil = (Get-Date).AddSeconds($DebounceSeconds)
            Write-ListenerLog "WAKE queued for $($debounceUntil.ToString('HH:mm:ss'))"
          }
        }

        if ($wakePending -and (Get-Date) -ge $debounceUntil) {
          $wakePending = $false
          Invoke-AgentWake
        }
      }
    } catch {
      if ($Once) {
        Write-ListenerLog "POLL ERROR: $($_.Exception.Message)"
      } else {
        Write-ListenerLog "STREAM INTERRUPTED: $($_.Exception.Message) — reconnecting in 10s"
        Start-Sleep -Seconds 10
      }
    } finally {
      if ($reader) { $reader.Dispose() }
      if ($client) { $client.Dispose() }
    }
  } while (-not $Once)
} finally {
  if ($mutex) {
    try { $mutex.ReleaseMutex() } catch {}
    $mutex.Dispose()
  }
}
