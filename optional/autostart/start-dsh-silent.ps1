# Start the DSH desktop application hidden/background for the current user:
# launch it if missing, then close its main window to the system tray.
# Set DSH_EXE (see config.example); optional DSH_EXE_ARGS may hold extra args.
$ErrorActionPreference = 'Continue'
$exe = if ($env:DSH_EXE) { $env:DSH_EXE } else { '<DSH_EXECUTABLE>' }
$exeArgs = if ($env:DSH_EXE_ARGS) { $env:DSH_EXE_ARGS } else { '' }

function Get-DshMainProcesses {
  return @(Get-CimInstance Win32_Process -Filter "Name='DeepSeek Harness.exe'" -ErrorAction SilentlyContinue |
    Where-Object {
      $_.CommandLine -and
      $_.CommandLine -notmatch '--type=' -and
      $_.CommandLine -notmatch '--profile' -and
      $_.CommandLine -notmatch '--expose-internals' -and
      $_.CommandLine -notmatch 'runner\.js' -and
      $_.CommandLine -notmatch '--patch'
    })
}

if ((Get-DshMainProcesses).Count -eq 0) {
  try {
    if ($exeArgs) { Start-Process -FilePath $exe -ArgumentList $exeArgs -WindowStyle Hidden }
    else { Start-Process -FilePath $exe -WindowStyle Hidden }
  } catch {}
}

Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class DshWindowCloser {
  [DllImport("user32.dll", SetLastError = true)]
  public static extern bool PostMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);
}
"@

$deadline = (Get-Date).AddSeconds(30)
while ((Get-Date) -lt $deadline) {
  $p = Get-Process -Name 'DeepSeek Harness' -ErrorAction SilentlyContinue |
    Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
  if ($p) {
    try { [void][DshWindowCloser]::PostMessage($p.MainWindowHandle, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero) } catch {}
    break
  }
  Start-Sleep -Milliseconds 250
}
