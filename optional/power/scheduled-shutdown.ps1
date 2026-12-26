# Daily scheduled shutdown/sleep with idle check and cancelable countdown.
# Paths/config come from environment variables (see config.example):
#   POWER_DIR, POWER_MODE_FILE, POWER_LOG_FILE.
# mode file contains "shutdown" (default) or "sleep".
$ErrorActionPreference = 'Stop'
$Root = if ($env:POWER_DIR) { $env:POWER_DIR } else { '<POWER_DIR>' }
$LogFile = if ($env:POWER_LOG_FILE) { $env:POWER_LOG_FILE } else { Join-Path $Root 'logs\power.log' }
$ModeFile = if ($env:POWER_MODE_FILE) { $env:POWER_MODE_FILE } else { Join-Path $Root 'night-mode.txt' }

New-Item -ItemType Directory -Force -Path (Split-Path $LogFile -Parent) | Out-Null
function Log([string]$m) {
  try { Add-Content -Path $LogFile -Value ('{0} {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m) -Encoding UTF8 } catch {}
}

Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class IdleProbe {
  [StructLayout(LayoutKind.Sequential)] public struct LASTINPUTINFO { public uint cbSize; public uint dwTime; }
  [DllImport("user32.dll")] public static extern bool GetLastInputInfo(ref LASTINPUTINFO lii);
  [DllImport("kernel32.dll")] public static extern uint GetTickCount();
  public static uint IdleMs() {
    LASTINPUTINFO lii = new LASTINPUTINFO(); lii.cbSize = (uint)Marshal.SizeOf(typeof(LASTINPUTINFO));
    if (!GetLastInputInfo(ref lii)) return 0;
    return unchecked((uint)GetTickCount() - lii.dwTime);
  }
}
"@

$idleMin = [math]::Round([IdleProbe]::IdleMs() / 60000.0, 1)
$editorNames = @('WINWORD','EXCEL','POWERPNT','notepad','Code','devenv','SublimeText','Obsidian','Typora','notepad++','Photoshop','Illustrator','Premiere','AfterFX','Unity','blender')
$editors = @(Get-Process -Name $editorNames -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle -and $_.MainWindowTitle.Trim() })
if ($idleMin -lt 10 -or $editors.Count -gt 0) {
  Log ("skip this night: user active or editor window open (idle={0}min, apps={1})" -f $idleMin, (($editors | ForEach-Object { $_.ProcessName }) -join ','))
  exit 0
}
Log ("starting countdown (idle={0}min)" -f $idleMin)

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$script:Remaining = 300
$script:Cancel = $false
$script:Form = New-Object System.Windows.Forms.Form
$script:Form.Text = '定时关机'
$script:Form.Size = New-Object System.Drawing.Size(500, 210)
$script:Form.StartPosition = 'CenterScreen'
$script:Form.TopMost = $true
$script:Form.FormBorderStyle = 'FixedDialog'
$script:Form.MaximizeBox = $false
$script:Form.MinimizeBox = $false
$script:Label = New-Object System.Windows.Forms.Label
$script:Label.Dock = 'Fill'
$script:Label.TextAlign = 'MiddleCenter'
$script:Label.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 12)
$script:Button = New-Object System.Windows.Forms.Button
$script:Button.Text = '取消关机，继续使用'
$script:Button.Dock = 'Bottom'
$script:Button.Height = 46
$script:Button.Add_Click({ $script:Cancel = $true; $script:Form.Close() })
$script:Form.Controls.Add($script:Label)
$script:Form.Controls.Add($script:Button)
$script:Form.Add_FormClosing({ param($sender, $e) if ($script:Remaining -gt 0) { $script:Cancel = $true } })
$script:Timer = New-Object System.Windows.Forms.Timer
$script:Timer.Interval = 1000
$script:Timer.Add_Tick({
  $script:Remaining -= 1
  $idleNow = [IdleProbe]::IdleMs() / 1000.0
  if ($idleNow -lt 20 -and $script:Remaining -lt 295) {
    $script:Cancel = $true
    $script:Timer.Stop()
    $script:Form.Close()
    return
  }
  if ($script:Remaining -le 0) {
    $script:Timer.Stop()
    $script:Form.Close()
    return
  }
  $mins = [math]::Floor($script:Remaining / 60)
  $secs = $script:Remaining % 60
  $script:Label.Text = ("将在 {0} 分 {1} 秒后关机`n`n动一下鼠标/键盘，或点击下方按钮即可取消" -f $mins, $secs)
})
$script:Form.Add_Shown({
  $script:Label.Text = "将在 5 分 0 秒后关机`n`n动一下鼠标/键盘，或点击下方按钮即可取消"
  $script:Timer.Start()
})
[void]$script:Form.ShowDialog()
$script:Timer.Dispose()

if ($script:Cancel) {
  Log 'countdown cancelled (user activity or button)'
  exit 0
}

$mode = 'shutdown'
if (Test-Path $ModeFile) {
  $m = (Get-Content $ModeFile -Raw -ErrorAction SilentlyContinue).Trim().ToLower()
  if ($m -eq 'sleep') { $mode = 'sleep' }
}
if ($mode -eq 'sleep') {
  Log 'countdown finished; entering sleep'
  & rundll32.exe powrprof.dll,SetSuspendState 0,1,0
} else {
  Log 'countdown finished; initiating shutdown'
  & shutdown.exe /s /t 20 /d p:0:0 /c 'Scheduled shutdown'
}
exit 0
