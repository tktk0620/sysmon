# SysMon - small always-on-top CPU / Memory / Disk monitor for the desktop.
# Run with: powershell -STA -File sysmon.ps1   (or double-click start-sysmon.vbs)
# Drag to move. Right-click for menu (always on top / exit). Position is remembered.

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, Microsoft.VisualBasic

$ErrorActionPreference = 'Stop'

# Toggle: if SysMon is already running, close it and exit (so one hotkey shows/hides it).
$others = Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
    Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -match 'sysmon\.ps1' }
if ($others) {
    $others | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    exit
}
$stateFile = Join-Path $PSScriptRoot 'sysmon.pos.json'
$HistLen   = 60          # samples kept in each sparkline
$Interval  = 1000        # ms between samples

# ---------- helpers ----------
$bc = New-Object Windows.Media.BrushConverter
function Brush([string]$hex) { $b = $bc.ConvertFromString($hex); $b.Freeze(); $b }

function New-Counter($cat, $name, $inst) {
    try { $p = New-Object Diagnostics.PerformanceCounter($cat, $name, $inst); $null = $p.NextValue(); $p } catch { $null }
}

function Format-Bytes([double]$b) {
    if ($b -ge 1GB) { '{0:N1} GB' -f ($b / 1GB) }
    elseif ($b -ge 1MB) { '{0:N1} MB' -f ($b / 1MB) }
    elseif ($b -ge 1KB) { '{0:N0} KB' -f ($b / 1KB) }
    else { '{0:N0} B' -f $b }
}

$ColLabel = Brush '#99FFFFFF'
$ColSub   = Brush '#80FFFFFF'
$ColValue = Brush '#FFFFFFFF'
$ColWarn  = Brush '#FFF59E0B'
$ColCrit  = Brush '#FFF87171'

function New-Row([string]$name, [string]$hex, [string]$fillHex) {
    $sp = New-Object Windows.Controls.StackPanel
    $sp.Margin = New-Object Windows.Thickness(0, 5, 0, 5)

    $g = New-Object Windows.Controls.Grid
    $l = New-Object Windows.Controls.TextBlock
    $l.Text = $name; $l.Foreground = $ColLabel; $l.FontSize = 11; $l.VerticalAlignment = 'Bottom'
    $v = New-Object Windows.Controls.TextBlock
    $v.Foreground = $ColValue; $v.FontSize = 14; $v.FontWeight = [Windows.FontWeights]::SemiBold
    $v.HorizontalAlignment = 'Right'; $v.Text = '--'
    [void]$g.Children.Add($l); [void]$g.Children.Add($v)

    $c = New-Object Windows.Controls.Canvas
    $c.Height = 26; $c.Margin = New-Object Windows.Thickness(0, 4, 0, 0)
    $c.Background = Brush '#12FFFFFF'; $c.ClipToBounds = $true
    $fill = New-Object Windows.Shapes.Polygon
    $fill.Fill = Brush $fillHex
    $line = New-Object Windows.Shapes.Polyline
    $line.Stroke = Brush $hex; $line.StrokeThickness = 1.5; $line.StrokeLineJoin = 'Round'
    [void]$c.Children.Add($fill); [void]$c.Children.Add($line)

    $s = New-Object Windows.Controls.TextBlock
    $s.Foreground = $ColSub; $s.FontSize = 10; $s.Margin = New-Object Windows.Thickness(0, 3, 0, 0)
    $s.TextTrimming = 'CharacterEllipsis'

    [void]$sp.Children.Add($g); [void]$sp.Children.Add($c); [void]$sp.Children.Add($s)
    @{ Panel = $sp; Value = $v; Line = $line; Fill = $fill; Sub = $s; Canvas = $c
       Hist = New-Object 'System.Collections.Generic.List[double]' }
}

function Update-Spark($row, [double]$pct) {
    $h = $row.Hist
    $h.Add([math]::Max(0, [math]::Min(100, $pct)))
    while ($h.Count -gt $HistLen) { $h.RemoveAt(0) }
    $w = $row.Canvas.ActualWidth; $ht = $row.Canvas.ActualHeight
    if ($w -le 0) { return }
    $step = $w / ($HistLen - 1)
    $x0 = $w - ($h.Count - 1) * $step
    $pts = New-Object Windows.Media.PointCollection
    for ($i = 0; $i -lt $h.Count; $i++) {
        $pts.Add((New-Object Windows.Point(($x0 + $i * $step), ($ht - 1 - $h[$i] / 100 * ($ht - 2)))))
    }
    $row.Line.Points = $pts
    $poly = New-Object Windows.Media.PointCollection
    foreach ($pt in $pts) { $poly.Add($pt) }
    $poly.Add((New-Object Windows.Point($w, $ht)))
    $poly.Add((New-Object Windows.Point($x0, $ht)))
    $row.Fill.Points = $poly
}

function Set-Level($row, [double]$pct) {
    $row.Value.Foreground = if ($pct -ge 90) { $ColCrit } elseif ($pct -ge 75) { $ColWarn } else { $ColValue }
}

# ---------- counters ----------
$cpuCtr = New-Counter 'Processor Information' '% Processor Utility' '_Total'
if (-not $cpuCtr) { $cpuCtr = New-Counter 'Processor' '% Processor Time' '_Total' }
$diskIdle  = New-Counter 'PhysicalDisk' '% Idle Time' '_Total'
$diskRead  = New-Counter 'PhysicalDisk' 'Disk Read Bytes/sec' '_Total'
$diskWrite = New-Counter 'PhysicalDisk' 'Disk Write Bytes/sec' '_Total'
$ci = New-Object Microsoft.VisualBasic.Devices.ComputerInfo
$cores = [Environment]::ProcessorCount

# ---------- window ----------
$win = New-Object Windows.Window
$win.Title = 'SysMon'; $win.Width = 250; $win.SizeToContent = 'Height'
$win.WindowStyle = 'None'; $win.AllowsTransparency = $true
$win.Background = [Windows.Media.Brushes]::Transparent
$win.Topmost = $true; $win.ShowInTaskbar = $false; $win.ResizeMode = 'NoResize'
$win.FontFamily = New-Object Windows.Media.FontFamily('Segoe UI')

$border = New-Object Windows.Controls.Border
$border.CornerRadius = New-Object Windows.CornerRadius(10)
$border.Background = Brush '#E6181A20'
$border.BorderBrush = Brush '#30FFFFFF'; $border.BorderThickness = New-Object Windows.Thickness(1)
$border.Padding = New-Object Windows.Thickness(13, 8, 13, 9)

$stack = New-Object Windows.Controls.StackPanel
$rowCpu  = New-Row 'CPU'    '#FF60A5FA' '#3360A5FA'
$rowMem  = New-Row 'MEMORY' '#FFA78BFA' '#33A78BFA'
$rowDisk = New-Row 'DISK'   '#FF34D399' '#3334D399'
foreach ($r in $rowCpu, $rowMem, $rowDisk) { [void]$stack.Children.Add($r.Panel) }
$border.Child = $stack
$win.Content = $border

# context menu
$menu = New-Object Windows.Controls.ContextMenu
$miTop = New-Object Windows.Controls.MenuItem
$miTop.Header = 'Always on top'; $miTop.IsCheckable = $true; $miTop.IsChecked = $true
$miTop.Add_Click({ $win.Topmost = $miTop.IsChecked })
$miTaskMgr = New-Object Windows.Controls.MenuItem
$miTaskMgr.Header = 'Open Task Manager'
$miTaskMgr.Add_Click({ Start-Process taskmgr.exe })
$miExit = New-Object Windows.Controls.MenuItem
$miExit.Header = 'Exit'
$miExit.Add_Click({ $win.Close() })
[void]$menu.Items.Add($miTop); [void]$menu.Items.Add($miTaskMgr)
[void]$menu.Items.Add((New-Object Windows.Controls.Separator)); [void]$menu.Items.Add($miExit)
$border.ContextMenu = $menu

function Save-Position {
    try { @{ Left = $win.Left; Top = $win.Top } | ConvertTo-Json | Set-Content -Path $stateFile -Encoding ASCII } catch {}
}
# DragMove blocks until the mouse is released, so save right after it.
$win.Add_MouseLeftButtonDown({ try { $win.DragMove(); Save-Position } catch {} })

# position: restore saved, else bottom-right of work area
$win.Add_ContentRendered({
    $wa = [Windows.SystemParameters]::WorkArea
    $placed = $false
    if (Test-Path $stateFile) {
        try {
            $s = Get-Content $stateFile -Raw | ConvertFrom-Json
            $vl = [Windows.SystemParameters]::VirtualScreenLeft; $vt = [Windows.SystemParameters]::VirtualScreenTop
            $vw = [Windows.SystemParameters]::VirtualScreenWidth; $vh = [Windows.SystemParameters]::VirtualScreenHeight
            if ($s.Left -ge $vl -and $s.Left -lt ($vl + $vw - 40) -and $s.Top -ge $vt -and $s.Top -lt ($vt + $vh - 40)) {
                $win.Left = $s.Left; $win.Top = $s.Top; $placed = $true
            }
        } catch {}
    }
    if (-not $placed) {
        $win.Left = $wa.Right - $win.ActualWidth - 16
        $win.Top  = $wa.Bottom - $win.ActualHeight - 16
    }
})
$win.Add_Closing({ Save-Position })

# ---------- sampling ----------
$script:tick = 0
$script:topText = ''

$timer = New-Object Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds($Interval)
$timer.Add_Tick({
    try {
        # CPU
        $cpu = if ($cpuCtr) { [math]::Min(100, $cpuCtr.NextValue()) } else { 0 }
        $rowCpu.Value.Text = '{0:N0} %' -f $cpu
        $rowCpu.Sub.Text = "$cores logical cores"
        Set-Level $rowCpu $cpu
        Update-Spark $rowCpu $cpu

        # Memory
        $total = [double]$ci.TotalPhysicalMemory
        $avail = [double]$ci.AvailablePhysicalMemory
        $used = $total - $avail
        $mp = $used / $total * 100
        $rowMem.Value.Text = '{0:N1} / {1:N1} GB' -f ($used / 1GB), ($total / 1GB)
        if ($script:tick % 5 -eq 0) {
            $sum = @{}
            foreach ($p in [Diagnostics.Process]::GetProcesses()) {
                try { $sum[$p.ProcessName] = [double]$sum[$p.ProcessName] + $p.WorkingSet64 } catch {}
                $p.Dispose()
            }
            $top = $sum.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 2
            $script:topText = ($top | ForEach-Object { '{0} {1}' -f $_.Key, (Format-Bytes $_.Value) }) -join '  |  '
        }
        $rowMem.Sub.Text = '{0:N0}% used  |  {1}' -f $mp, $script:topText
        Set-Level $rowMem $mp
        Update-Spark $rowMem $mp

        # Disk
        $active = if ($diskIdle) { [math]::Max(0, [math]::Min(100, 100 - $diskIdle.NextValue())) } else { 0 }
        $rd = if ($diskRead)  { $diskRead.NextValue() }  else { 0 }
        $wr = if ($diskWrite) { $diskWrite.NextValue() } else { 0 }
        $rowDisk.Value.Text = '{0:N0} %' -f $active
        $c = New-Object IO.DriveInfo('C')
        $rowDisk.Sub.Text = 'R {0}/s  W {1}/s  |  C: {2:N0} GB free' -f (Format-Bytes $rd), (Format-Bytes $wr), ($c.AvailableFreeSpace / 1GB)
        Set-Level $rowDisk $active
        Update-Spark $rowDisk $active
    } catch {
        $rowCpu.Sub.Text = "error: $($_.Exception.Message)"
    }
    $script:tick++
})
$timer.Start()

[void]$win.ShowDialog()
$timer.Stop()
