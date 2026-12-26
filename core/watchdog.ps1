# Generic logon watchdog for the DSH file-protocol listener.
# Configure paths with environment variables (see config.example) or edit the
# placeholder defaults below. Starts the listener hidden if it is not running.
$ErrorActionPreference = 'Continue'
$SharedDir = if ($env:SHARED_DIR) { $env:SHARED_DIR } else { '<SHARED_DIR>' }
$LogDir = if ($env:LOG_DIR) { $env:LOG_DIR } else { Join-Path $SharedDir 'logs' }
$StateFile = if ($env:WATCHDOG_STATE_FILE) { $env:WATCHDOG_STATE_FILE } else { Join-Path $LogDir 'watchdog-state.json' }
$ListenerScript = if ($env:LISTENER_SCRIPT) { $env:LISTENER_SCRIPT } else { Join-Path $SharedDir 'dsh-listener.py' }
$ListenerPython = if ($env:LISTENER_PYTHON) { $env:LISTENER_PYTHON } else { '<PYTHONW_EXECUTABLE>' }
$PollSeconds = 20
$LogFile = Join-Path $LogDir 'watchdog.log'

New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
function Log([string]$Message) {
  try { Add-Content -Path $LogFile -Value ('{0} {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message) -Encoding UTF8 } catch {}
}

$mutex = New-Object System.Threading.Mutex($false, 'DshFileListenerWatchdog')
$gotMutex = $false
try { $gotMutex = $mutex.WaitOne(0) } catch { $gotMutex = $true }
if (-not $gotMutex) { exit 0 }

function Get-ListenerProcs {
  return @(Get-CimInstance Win32_Process -Filter "Name='pythonw.exe' OR Name='python.exe'" -ErrorAction SilentlyContinue |
    Where-Object { $_.CommandLine -and $_.CommandLine -like "*$([System.IO.Path]::GetFileName($ListenerScript))*" })
}

function Allowed([string]$Key, [int]$Max, [int]$WindowMinutes) {
  $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
  $attempts = @{}
  try {
    if (Test-Path $StateFile) {
      $obj = Get-Content $StateFile -Raw -Encoding UTF8 | ConvertFrom-Json
      foreach ($p in $obj.PSObject.Properties) { $attempts[$p.Name] = @($p.Value) }
    }
  } catch {}
  $list = @()
  if ($attempts.ContainsKey($Key)) { $list = @($attempts[$Key]) }
  $cut = $now - ($WindowMinutes * 60)
  $list = @($list | Where-Object { [int64]$_ -ge $cut })
  if ($list.Count -ge $Max) { return $false }
  $list += $now
  $attempts[$Key] = $list
  try {
    $tmp = $StateFile + '.tmp'
    ($attempts | ConvertTo-Json -Depth 5) | Set-Content -Path $tmp -Encoding UTF8
    Move-Item -Force $tmp $StateFile
  } catch {}
  return $true
}

Log 'watchdog started'
while ($true) {
  try {
    $procs = @(Get-ListenerProcs)
    if ($procs.Count -eq 0) {
      if (Allowed 'listener-start' 10 30) {
        Log 'listener missing; starting it'
        try {
          Start-Process -FilePath $ListenerPython -ArgumentList @($ListenerScript) -WorkingDirectory $SharedDir -WindowStyle Hidden
        } catch { Log ("listener start failed: $($_.Exception.Message)") }
      }
    }
  } catch {
    Log ("watchdog loop error: $($_.Exception.Message)")
  }
  Start-Sleep -Seconds $PollSeconds
}
