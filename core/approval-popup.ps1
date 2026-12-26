param(
  [Parameter(Mandatory = $true)][string]$RequestFile,
  [Parameter(Mandatory = $true)][string]$ResultFile,
  [switch]$SmokeTest
)
$ErrorActionPreference = 'Stop'

$script:ResultFile = $ResultFile
$script:PopupLog = if ($env:APPROVAL_POPUP_LOG) { $env:APPROVAL_POPUP_LOG } else { '<LOG_DIR>/approval-popups.log' }

function Write-ResultFile {
  param([string]$Decision, [bool]$TimedOut)
  $obj = [ordered]@{
    decision  = $Decision
    timedOut  = $TimedOut
    decidedAt = [DateTimeOffset]::Now.ToString('o')
  }
  $json = $obj | ConvertTo-Json -Compress
  [System.IO.File]::WriteAllText($script:ResultFile, $json, (New-Object System.Text.UTF8Encoding($false)))
}

try {
  Add-Type -AssemblyName System.Windows.Forms
  Add-Type -AssemblyName System.Drawing
  Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class ConsoleHider {
  [DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
}
"@
  Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class PopupWin32 {
  [StructLayout(LayoutKind.Sequential)]
  public struct FLASHWINFO { public uint cbSize; public IntPtr hwnd; public uint dwFlags; public uint uCount; public uint dwTimeout; }
  [DllImport("user32.dll")] public static extern bool FlashWindowEx(ref FLASHWINFO pwfi);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
  public static void Flash(IntPtr h) {
    FLASHWINFO f = new FLASHWINFO();
    f.cbSize = (uint)Marshal.SizeOf(typeof(FLASHWINFO));
    f.hwnd = h;
    f.dwFlags = 15;
    f.uCount = 6;
    f.dwTimeout = 0;
    FlashWindowEx(ref f);
  }
}
"@
  [System.Windows.Forms.Application]::EnableVisualStyles()

  $raw = [System.IO.File]::ReadAllText($RequestFile, [System.Text.Encoding]::UTF8)
  $req = $raw | ConvertFrom-Json

  $timeoutSeconds = 120
  if ($null -ne $req.TimeoutSeconds) { $timeoutSeconds = [int]$req.TimeoutSeconds }
  if ($timeoutSeconds -lt 5) { $timeoutSeconds = 5 }

  $script:deadline = [DateTime]::UtcNow.AddSeconds($timeoutSeconds)
  $script:finished = $false
  $script:decision = $null
  $script:timedOut = $false

  $script:form = New-Object System.Windows.Forms.Form
  $script:form.Text = [string]$req.WindowTitle
  $script:form.StartPosition = 'CenterScreen'
  $script:form.TopMost = $true
  $script:form.ShowInTaskbar = $true
  $script:form.FormBorderStyle = 'FixedDialog'
  $script:form.MaximizeBox = $false
  $script:form.MinimizeBox = $false
  $script:form.ClientSize = New-Object System.Drawing.Size(720, 520)
  $script:form.BackColor = [System.Drawing.Color]::White
  $script:form.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 10)

  $script:title = New-Object System.Windows.Forms.Label
  $script:title.Text = [string]$req.Title
  $script:title.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 14, [System.Drawing.FontStyle]::Bold)
  $script:title.ForeColor = [System.Drawing.Color]::FromArgb(20, 40, 90)
  $script:title.Location = New-Object System.Drawing.Point(20, 16)
  $script:title.Size = New-Object System.Drawing.Size(680, 34)

  $script:subtitle = New-Object System.Windows.Forms.Label
  $script:subtitle.Text = [string]$req.Subtitle
  $script:subtitle.ForeColor = [System.Drawing.Color]::FromArgb(90, 90, 90)
  $script:subtitle.Location = New-Object System.Drawing.Point(20, 52)
  $script:subtitle.Size = New-Object System.Drawing.Size(680, 24)

  $script:details = New-Object System.Windows.Forms.TextBox
  $script:details.Multiline = $true
  $script:details.ReadOnly = $true
  $script:details.ScrollBars = 'Vertical'
  $script:details.BorderStyle = 'FixedSingle'
  $script:details.BackColor = [System.Drawing.Color]::FromArgb(248, 249, 252)
  $script:details.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 10)
  $script:details.Location = New-Object System.Drawing.Point(20, 84)
  $script:details.Size = New-Object System.Drawing.Size(680, 330)
  $script:details.Text = [string]$req.Details
  $script:details.TabStop = $false

  $script:countdown = New-Object System.Windows.Forms.Label
  $script:countdown.ForeColor = [System.Drawing.Color]::FromArgb(180, 60, 40)
  $script:countdown.Location = New-Object System.Drawing.Point(20, 424)
  $script:countdown.Size = New-Object System.Drawing.Size(680, 26)
  $script:countdown.Text = ([string]$req.TimeoutLabel -f $timeoutSeconds)

  $script:approve = New-Object System.Windows.Forms.Button
  $script:approve.Text = [string]$req.ApproveLabel
  $script:approve.Location = New-Object System.Drawing.Point(380, 462)
  $script:approve.Size = New-Object System.Drawing.Size(150, 40)
  $script:approve.BackColor = [System.Drawing.Color]::FromArgb(30, 110, 220)
  $script:approve.ForeColor = [System.Drawing.Color]::White
  $script:approve.FlatStyle = 'Flat'
  $script:approve.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 10, [System.Drawing.FontStyle]::Bold)

  $script:reject = New-Object System.Windows.Forms.Button
  $script:reject.Text = [string]$req.RejectLabel
  $script:reject.Location = New-Object System.Drawing.Point(550, 462)
  $script:reject.Size = New-Object System.Drawing.Size(150, 40)

  $script:form.Controls.AddRange(@(
    $script:title,
    $script:subtitle,
    $script:details,
    $script:countdown,
    $script:approve,
    $script:reject
  ))

  $script:form.AcceptButton = $script:approve
  $script:form.CancelButton = $script:reject

  if ($SmokeTest) {
    Write-ResultFile -Decision 'smoke-ok' -TimedOut $false
    $script:form.Dispose()
    exit 0
  }

  $script:timer = New-Object System.Windows.Forms.Timer
  $script:timer.Interval = 500

  $script:approve.Add_Click({
    if ($script:finished) { return }
    $script:finished = $true
    $script:decision = 'approved'
    $script:timedOut = $false
    $script:timer.Stop()
    $script:form.Close()
  })

  $script:reject.Add_Click({
    if ($script:finished) { return }
    $script:finished = $true
    $script:decision = 'rejected'
    $script:timedOut = $false
    $script:timer.Stop()
    $script:form.Close()
  })

  $script:form.Add_FormClosing({
    if (-not $script:finished) {
      $script:finished = $true
      $script:decision = 'rejected'
      $script:timedOut = $false
      $script:timer.Stop()
    }
  })

  $script:timer.Add_Tick({
    $remaining = [int][Math]::Ceiling(($script:deadline - [DateTime]::UtcNow).TotalSeconds)
    if ($remaining -lt 0) { $remaining = 0 }
    $script:countdown.Text = ([string]$req.TimeoutLabel -f $remaining)
    if ($remaining -le 0 -and -not $script:finished) {
      $script:finished = $true
      $script:decision = 'rejected'
      $script:timedOut = $true
      $script:timer.Stop()
      $script:form.Close()
    }
  })

  $script:form.Add_Shown({
    try {
      $script:form.Activate()
      $script:form.BringToFront()
      [void][ConsoleHider]::ShowWindow([ConsoleHider]::GetConsoleWindow(), 0)
      [void][PopupWin32]::SetForegroundWindow($script:form.Handle)
      [PopupWin32]::Flash($script:form.Handle)
    } catch {}
    try {
      $sid = (Get-Process -Id $PID -ErrorAction SilentlyContinue).SessionId
      $line = '{0} shown pid={1} session={2} interactive={3} hwnd={4} visible={5} topmost={6} bounds={7}' -f (Get-Date -Format 'o'), $PID, $sid, [Environment]::UserInteractive, $script:form.Handle, $script:form.Visible, $script:form.TopMost, $script:form.Bounds
      Add-Content -Path $script:PopupLog -Value $line -Encoding UTF8
    } catch {}
    $script:timer.Start()
  })

  [void]$script:form.ShowDialog()

  if (-not $script:finished) {
    $script:finished = $true
    $script:decision = 'rejected'
    $script:timedOut = $false
  }

  $script:timer.Stop()
  $script:form.Dispose()

  Write-ResultFile -Decision ([string]$script:decision) -TimedOut ([bool]$script:timedOut)

  if ($script:decision -eq 'approved') { exit 0 }
  if ($script:timedOut) { exit 3 }
  exit 2
}
catch {
  try { Write-ResultFile -Decision 'error' -TimedOut $false } catch {}
  try {
    [System.IO.File]::WriteAllText(
      ($script:ResultFile + '.err'),
      ([string]$_ + "`n" + [string]$_.ScriptStackTrace),
      (New-Object System.Text.UTF8Encoding($false))
    )
  } catch {}
  exit 4
}
