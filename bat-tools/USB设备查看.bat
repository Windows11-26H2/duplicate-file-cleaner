@echo off
setlocal EnableExtensions
title USB 设备查看器（当前在位）
color 0B

echo ==============================================================================
echo    USB 设备查看器 —— 只看当前插着的设备
echo ------------------------------------------------------------------------------
echo    用法：双击即可，不用拖入任何东西，纯查询不改系统。
echo    显示：1) USB 主控器  2) 主控器下挂的设备分支  3) 每个设备明细
echo          4) U盘/移动硬盘及盘符  5) 汇总
echo    说明：只列当前在位的设备；已经拔掉的历史设备不显示。
echo          只用 WMI 与系统自带组件，Windows 7 / 8 / 8.1 / 10 / 11 通用。
echo ==============================================================================
echo.

%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$s=(Get-Content -LiteralPath '%~f0' -Encoding Default) -join [char]10; iex ($s -replace '(?s)^.*?#PSSTART#\r?\n','')"

echo.
echo 按任意键退出 ...
pause >nul
endlocal
exit /b 0

#PSSTART#
try { [Console]::OutputEncoding = [System.Text.Encoding]::GetEncoding(936) } catch {}
$ErrorActionPreference = 'SilentlyContinue'
$log = New-Object System.Collections.Generic.List[string]
function W([string]$s) { Write-Host $s; [void]$log.Add($s) }
$sep = ('=' * 78)

W $sep
W ('  USB 设备查看     ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + '    计算机：' + $env:COMPUTERNAME)
W $sep

$classMap = @{
    'USB' = '总线/集线器'; 'USBDevice' = 'USB 设备'; 'HIDClass' = '键鼠等 HID'; 'DiskDrive' = 'U盘/移动硬盘'
    'CDROM' = '光驱'; 'Image' = '摄像头/扫描'; 'AudioEndpoint' = '音频'; 'MEDIA' = '多媒体'
    'Printer' = '打印机'; 'Net' = '网络设备'; 'Ports' = '串口'; 'Bluetooth' = '蓝牙'
    'Volume' = '卷'; 'WPD' = '便携设备'; 'Modem' = '调制解调器'
}
$errMap = @{
    1 = '设备未正确配置'; 3 = '驱动损坏或内存不足'; 10 = '设备无法启动'; 12 = '资源不足'
    14 = '需要重启'; 18 = '需重装驱动'; 19 = '注册表配置损坏'; 22 = '设备被禁用'
    24 = '设备缺失或工作不正常'; 28 = '未安装驱动'; 31 = '无法加载驱动'; 32 = '驱动启动失败'
    37 = '驱动初始化失败'; 39 = '驱动损坏'; 43 = '设备报告故障已停用'; 52 = '驱动签名验证失败'
}

function GetVidPid([string]$id) {
    $v = ''
    if ($id -match 'VID_([0-9A-Fa-f]{4})') { $v = $matches[1].ToUpper() }
    $p = ''
    if ($id -match 'PID_([0-9A-Fa-f]{4})') { $p = $matches[1].ToUpper() }
    if ($v) { return ('VID ' + $v + '  PID ' + $p) }
    return ''
}

function GetClassOf([string]$pnpId, $obj) {
    $guid = ''
    if ($obj) { $guid = [string]$obj.ClassGuid }
    if (-not $guid) {
        $rk = 'HKLM:\SYSTEM\CurrentControlSet\Enum\' + $pnpId
        $guid = [string](Get-ItemProperty -LiteralPath $rk).ClassGUID
    }
    if (-not $guid) { return '' }
    $rk2 = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\' + $guid
    $c = [string](Get-ItemProperty -LiteralPath $rk2).Class
    if (-not $c) { return '' }
    $cn = $classMap[$c]
    if ($cn) { return ($c + ' / ' + $cn) }
    return $c
}

function GetIdFromPath([string]$pth) {
    if ($pth -match 'DeviceID="([^"]+)"') { return $matches[1].Replace('\\', '\') }
    return ''
}

function ShowState($d) {
    $code = $d.ConfigManagerErrorCode
    if ($code -eq 0 -or $code -eq $null) { return '正常' }
    $t = $errMap[[int]$code]
    if (-not $t) { $t = '异常' }
    return ('错误码 ' + $code + ' / ' + $t)
}

W ''
W '【1】USB 主控器'
$ctrls = @(Get-WmiObject Win32_USBController -ErrorAction SilentlyContinue)
if ($ctrls.Count -eq 0) {
    W '  （没有读到 USB 主控器）'
} else {
    foreach ($c in $ctrls) {
        $ver = 'USB 主控器'
        if ($c.Name -match 'eXtensible|xHCI|可扩展') { $ver = 'USB 3.x (xHCI)' }
        elseif ($c.Name -match 'Enhanced|EHCI|增强') { $ver = 'USB 2.0 (EHCI)' }
        elseif ($c.Name -match 'Universal|UHCI|OHCI|通用') { $ver = 'USB 1.1 (UHCI/OHCI)' }
        W ('  · ' + ([string]$c.Name).Trim() + '    [' + $ver + ']')
    }
}

W ''
W '【2】主控器下挂的当前设备（每个分支一条线）'
$pnp = @(Get-WmiObject Win32_PnPEntity -ErrorAction SilentlyContinue)
$byId = @{}
foreach ($d in $pnp) { if ($d.DeviceID) { $byId[[string]$d.DeviceID] = $d } }

$ctrlDev = @{}
$assoc = @(Get-WmiObject Win32_USBControllerDevice -ErrorAction SilentlyContinue)
foreach ($a in $assoc) {
    $cid = GetIdFromPath ([string]$a.Antecedent)
    $did = GetIdFromPath ([string]$a.Dependent)
    if ($cid -and $did) {
        if (-not $ctrlDev.ContainsKey($cid)) { $ctrlDev[$cid] = New-Object System.Collections.ArrayList }
        if (-not $ctrlDev[$cid].Contains($did)) { [void]$ctrlDev[$cid].Add($did) }
    }
}

$linked = @{}
foreach ($c in $ctrls) {
    $cid = [string]$c.DeviceID
    W ('■ ' + ([string]$c.Name).Trim())
    $kids = @($ctrlDev[$cid] | Where-Object { $_ -match '^(USB|USBSTOR)' })
    if ($kids.Count -eq 0) {
        W '    └─ （此主控器当前没有挂设备）'
    } else {
        for ($i = 0; $i -lt $kids.Count; $i++) {
            $kid = $kids[$i]
            $linked[$kid] = 1
            if ($i -eq ($kids.Count - 1)) { $br = '└─ ' } else { $br = '├─ ' }
            $o = $byId[$kid]
            $nm = ''
            if ($o) { $nm = $o.Name }
            if (-not $nm) { $nm = $kid }
            $vp = GetVidPid $kid
            $line = '    ' + $br + $nm
            if ($vp) { $line += '    [' + $vp + ']' }
            W $line
        }
    }
}

$others = @($pnp | Where-Object { $_.PNPDeviceID -match '^(USB|USBSTOR)' -and -not $linked.ContainsKey([string]$_.DeviceID) })
if ($others.Count -gt 0) {
    W ''
    W '  · 未归入上面分支的 USB 设备：'
    foreach ($o in $others) {
        W ('      - ' + $o.Name + '    ' + (GetVidPid ([string]$o.PNPDeviceID)))
    }
}

W ''
W '【3】当前在位 USB 设备明细'
$nodes = @($pnp | Where-Object { $_.PNPDeviceID -match '^(USB|USBSTOR)' } | Where-Object { $_.ConfigManagerErrorCode -ne 45 })
if ($nodes.Count -eq 0) {
    W '  （当前没有 USB 接口设备）'
} else {
    $i = 0
    foreach ($d in ($nodes | Sort-Object Name)) {
        $i++
        $nm = $d.Name
        if (-not $nm) { $nm = $d.Description }
        if (-not $nm) { $nm = '(未命名)' }
        W ('  ' + ([string]$i).PadLeft(3) + '. ' + $nm + '    [' + (ShowState $d) + ']')
        W ('       实例ID ' + $d.PNPDeviceID)
        $l3 = '       '
        $vp = GetVidPid ([string]$d.PNPDeviceID)
        if ($vp) { $l3 += $vp + '    ' }
        $cls = GetClassOf ([string]$d.PNPDeviceID) $d
        if ($cls) { $l3 += '类别 ' + $cls + '    ' }
        if ($d.Service) { $l3 += '驱动 ' + $d.Service }
        W $l3
    }
}

W ''
W '【4】U盘 / 移动硬盘 与盘符'
$udd = @(Get-WmiObject Win32_DiskDrive -ErrorAction SilentlyContinue | Where-Object { $_.InterfaceType -eq 'USB' })
if ($udd.Count -eq 0) {
    W '  （当前没有 USB 接口的磁盘）'
} else {
    foreach ($dd in $udd) {
        $letters = @()
        $q1 = 'ASSOCIATORS OF {Win32_DiskDrive.DeviceID="' + ([string]$dd.DeviceID).Replace('\', '\\') + '"} WHERE AssocClass=Win32_DiskDriveToDiskPartition'
        foreach ($pt in @(Get-WmiObject -Query $q1)) {
            $q2 = 'ASSOCIATORS OF {Win32_DiskPartition.DeviceID="' + ([string]$pt.DeviceID).Replace('\', '\\') + '"} WHERE AssocClass=Win32_LogicalDiskToPartition'
            foreach ($ld in @(Get-WmiObject -Query $q2)) { if ($ld.DeviceID) { $letters += $ld.DeviceID } }
        }
        $cap = 0
        if ($dd.Size) { $cap = [math]::Round($dd.Size / 1GB, 1) }
        $lt = '无盘符'
        if ($letters.Count -gt 0) { $lt = ($letters -join ', ') }
        W ('  · ' + ([string]$dd.Model).Trim() + '    容量 ' + $cap + ' GB    盘符 ' + $lt)
        if ($dd.SerialNumber) { W ('      序列号 ' + ([string]$dd.SerialNumber).Trim()) }
    }
}

W ''
$cur = @($nodes)
$hub = @($cur | Where-Object { $_.Name -match 'Hub|集线器' })
W '【5】汇总'
W ('  USB 主控器：' + $ctrls.Count + ' 个')
W ('  当前在位 USB 节点：' + $cur.Count + ' 个（其中集线器 ' + $hub.Count + ' 个）')
W ('  USB 磁盘：' + $udd.Count + ' 个')
W ''
W $sep

$txt = Join-Path ([Environment]::GetFolderPath('Desktop')) ('USB设备清单_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '.txt')
[System.IO.File]::WriteAllLines($txt, $log, (New-Object System.Text.UTF8Encoding($true)))
Write-Host ''
Write-Host ('记录已保存到桌面：' + $txt)
