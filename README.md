# SysMon

A small always-on-top CPU / Memory / Disk monitor for the Windows desktop.
It is a single PowerShell script (WPF) with nothing to install.

Windows デスクトップ用の小さな常駐モニター（CPU / メモリ / ディスク）。PowerShell スクリプト 1 本、インストール不要。

## Features

- **CPU**: total utilization and a 60-second sparkline
- **Memory**: used / total GB, percent used, and the 2 processes using the most memory
- **Disk**: active time %, read/write throughput, and free space on C:
- Values turn amber at 75% and red at 90%
- Borderless, semi-transparent window. Drag to move; the position is remembered
- Right-click menu: Always on top / Open Task Manager / Exit
- Toggle: launching it again while it is running closes it, so one hotkey shows and hides it

## Run

Double-click `start-sysmon.vbs` to start it without a console window, or run:

```powershell
powershell -STA -File sysmon.ps1
```

## Desktop shortcut with a hotkey (optional)

Create a shortcut whose target is:

```
C:\Windows\System32\wscript.exe "<path to>\start-sysmon.vbs"
```

Then set **Shortcut key** to `Ctrl+Alt+M` in its Properties. Pressing the hotkey toggles SysMon.

## Files

| File | Purpose |
| --- | --- |
| `sysmon.ps1` | The monitor (WPF window, performance counters) |
| `start-sysmon.vbs` | Launcher that hides the console window |
| `sysmon.pos.json` | Saved window position (created at runtime, git-ignored) |

## Requirements

Windows 10/11 with Windows PowerShell 5.1.
