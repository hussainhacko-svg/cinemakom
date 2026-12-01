<#
Real mouse and keyboard input on Windows, through SendInput, for checking
the app's mouse and key handling on a real Windows desktop (docs/DESKTOP.md
§8.3): the Windows counterpart of tool/virtual_mouse.py and wtype.
Coordinates are physical pixels of the virtual screen (the process is
DPI aware).

It has to run in the logged-on user's desktop session: an SSH session
can't move the mouse or see the screen. tool/windows_remote.sh runs it
there through a scheduled task.

Usage: windows_input.ps1 STEP...   (or -StepsFile FILE, one step a line)
  at:X,Y          put the cursor at X,Y
  click:BUTTON    left | right | middle | side (back) | extra (forward)
  down:BUTTON / up:BUTTON
  move:DX,DY      relative motion
  wheel:N         N notches down (negative: up)
  key:NAME        one key: Tab, Escape, Enter, Space, F5, Apps (the Menu
                  key), Left, Right, Up, Down, Home, End, Back, Delete, a
                  letter or digit, or a virtual-key code (0x5D)
  chord:A+B+C     keys held together, e.g. ctrl+f, shift+F10, alt+Left
  type:TEXT       Unicode text, as typed
  run:PATH        start a program (in this session)
  kill:NAME       stop every process called NAME (no .exe)
  wait:SECONDS
  shot:PATH       a PNG of the whole virtual screen
  window:NAME     print the main window of process NAME: its rectangle,
                  maximised or not
#>
param(
  [string]$StepsFile,
  [Parameter(ValueFromRemainingArguments = $true)][string[]]$Steps
)
$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName System.Drawing
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class WinInput {
  [StructLayout(LayoutKind.Sequential)] public struct MOUSEINPUT {
    public int dx, dy; public uint mouseData, dwFlags, time; public IntPtr dwExtraInfo; }
  [StructLayout(LayoutKind.Sequential)] public struct KEYBDINPUT {
    public ushort wVk, wScan; public uint dwFlags, time; public IntPtr dwExtraInfo; }
  [StructLayout(LayoutKind.Explicit)] public struct INPUTUNION {
    [FieldOffset(0)] public MOUSEINPUT mi; [FieldOffset(0)] public KEYBDINPUT ki; }
  [StructLayout(LayoutKind.Sequential)] public struct INPUT { public uint type; public INPUTUNION u; }
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
  [DllImport("user32.dll")] public static extern uint SendInput(uint n, INPUT[] inputs, int size);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool IsZoomed(IntPtr h);
  [DllImport("user32.dll")] public static extern int GetSystemMetrics(int i);

  static void Send(INPUT i) { SendInput(1, new[] { i }, Marshal.SizeOf(typeof(INPUT))); }
  public static void Mouse(uint flags, uint data, int dx, int dy) {
    var i = new INPUT { type = 0 };
    i.u.mi = new MOUSEINPUT { dx = dx, dy = dy, mouseData = data, dwFlags = flags };
    Send(i);
  }
  public static void Key(ushort vk, bool up) {
    var i = new INPUT { type = 1 };
    i.u.ki = new KEYBDINPUT { wVk = vk, dwFlags = up ? 2u : 0u };
    Send(i);
  }
  public static void Char(char c, bool up) {
    var i = new INPUT { type = 1 };
    i.u.ki = new KEYBDINPUT { wScan = c, dwFlags = 4u | (up ? 2u : 0u) };
    Send(i);
  }
}
'@
[void][WinInput]::SetProcessDPIAware()

# Mouse flags: down, up, and mouseData for the X buttons.
$buttons = @{
  left   = @(0x0002, 0x0004, 0)
  right  = @(0x0008, 0x0010, 0)
  middle = @(0x0020, 0x0040, 0)
  side   = @(0x0080, 0x0100, 1)   # XBUTTON1: Back
  extra  = @(0x0080, 0x0100, 2)   # XBUTTON2: Forward
}
$keys = @{
  tab = 0x09; escape = 0x1B; esc = 0x1B; enter = 0x0D; return = 0x0D; space = 0x20
  back = 0x08; backspace = 0x08; delete = 0x2E; home = 0x24; end = 0x23
  left = 0x25; up = 0x26; right = 0x27; down = 0x28; pageup = 0x21; pagedown = 0x22
  apps = 0x5D; menu = 0x5D; shift = 0x10; ctrl = 0x11; control = 0x11; alt = 0x12
  win = 0x5B; slash = 0xBF
}
function Get-Vk([string]$name) {
  $n = $name.ToLowerInvariant()
  if ($keys.ContainsKey($n)) { return [uint16]$keys[$n] }
  if ($n -match '^f([0-9]{1,2})$') { return [uint16](0x6F + [int]$Matches[1]) }
  if ($n -match '^0x[0-9a-f]+$') { return [uint16][Convert]::ToInt32($n, 16) }
  if ($n.Length -eq 1 -and $n -match '[a-z0-9]') { return [uint16][char]$n.ToUpperInvariant() }
  throw "unknown key: $name"
}

function Get-MainWindow([string]$name) {
  Get-Process -Name $name -ErrorAction SilentlyContinue |
    Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
}

if ($StepsFile) { $Steps = Get-Content $StepsFile | Where-Object { $_.Trim() -ne '' } }
foreach ($step in $Steps) {
  $kind, $arg = $step -split ':', 2
  switch ($kind) {
    'at' { $x, $y = $arg -split ','; [void][WinInput]::SetCursorPos([int]$x, [int]$y) }
    'move' { $x, $y = $arg -split ','; [WinInput]::Mouse(0x0001, 0, [int]$x, [int]$y) }
    'click' {
      $b = $buttons[$arg]
      [WinInput]::Mouse($b[0], $b[2], 0, 0); Start-Sleep -Milliseconds 60
      [WinInput]::Mouse($b[1], $b[2], 0, 0)
    }
    'down' { $b = $buttons[$arg]; [WinInput]::Mouse($b[0], $b[2], 0, 0) }
    'up' { $b = $buttons[$arg]; [WinInput]::Mouse($b[1], $b[2], 0, 0) }
    'wheel' {
      $n = [int]$arg
      for ($i = 0; $i -lt [Math]::Abs($n); $i++) {
        # WHEEL_DELTA 120 a notch; positive is away from the user (up).
        $delta = if ($n -gt 0) { -120 } else { 120 }
        [WinInput]::Mouse(0x0800, [uint32]($delta -band 0xFFFFFFFF), 0, 0)
        Start-Sleep -Milliseconds 40
      }
    }
    'key' { $vk = Get-Vk $arg; [WinInput]::Key($vk, $false); Start-Sleep -Milliseconds 30; [WinInput]::Key($vk, $true) }
    'chord' {
      $vks = @($arg -split '\+' | ForEach-Object { Get-Vk $_ })
      foreach ($vk in $vks) { [WinInput]::Key($vk, $false); Start-Sleep -Milliseconds 30 }
      [array]::Reverse($vks)
      foreach ($vk in $vks) { [WinInput]::Key($vk, $true); Start-Sleep -Milliseconds 30 }
    }
    'type' { foreach ($c in $arg.ToCharArray()) { [WinInput]::Char($c, $false); [WinInput]::Char($c, $true); Start-Sleep -Milliseconds 20 } }
    'run' { Start-Process -FilePath $arg }
    'kill' { Get-Process -Name $arg -ErrorAction SilentlyContinue | Stop-Process -Force }
    'wait' { Start-Sleep -Milliseconds ([double]$arg * 1000) }
    'shot' {
      $l = [WinInput]::GetSystemMetrics(76); $t = [WinInput]::GetSystemMetrics(77)
      $w = [WinInput]::GetSystemMetrics(78); $h = [WinInput]::GetSystemMetrics(79)
      $bmp = New-Object System.Drawing.Bitmap $w, $h
      $g = [System.Drawing.Graphics]::FromImage($bmp)
      $g.CopyFromScreen($l, $t, 0, 0, $bmp.Size)
      $bmp.Save($arg, [System.Drawing.Imaging.ImageFormat]::Png)
      $g.Dispose(); $bmp.Dispose()
    }
    'window' {
      $p = Get-MainWindow $arg
      if (-not $p) { "window $arg none"; break }
      $r = New-Object WinInput+RECT
      [void][WinInput]::GetWindowRect($p.MainWindowHandle, [ref]$r)
      "window $arg at $($r.Left),$($r.Top) size $($r.Right - $r.Left)x$($r.Bottom - $r.Top) maximised $([WinInput]::IsZoomed($p.MainWindowHandle))"
    }
    default { throw "unknown step: $step" }
  }
}
