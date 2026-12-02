@echo off
setlocal EnableExtensions EnableDelayedExpansion
title 系统信息速览
color 0B

echo ==============================================================================
echo    系统信息速览 —— 版本 / CPU / 内存 / 磁盘 / 开机时长，一屏看完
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
$os = Get-WmiObject Win32_OperatingSystem
$cs = Get-WmiObject Win32_ComputerSystem
$cpu = Get-WmiObject Win32_Processor | Select-Object -First 1
$disks = Get-WmiObject Win32_LogicalDisk -Filter 'DriveType=3'

$boot = $null
try { $boot = [System.Management.ManagementDateTimeConverter]::ToDateTime([string]$os.LastBootUpTime) } catch { $boot = $null }
$upText = '未知'
if ($boot) {
    $up = (Get-Date) - $boot
    $upText = ''
    if ($up.Days -gt 0) { $upText += ($up.Days.ToString() + ' 天 ') }
    $upText += ($up.Hours.ToString() + ' 小时 ' + $up.Minutes.ToString() + ' 分钟')
}

$memTotalGB = [math]::Round($cs.TotalPhysicalMemory / 1GB, 1)
$memFreeGB = [math]::Round($os.FreePhysicalMemory / 1MB, 2)

Write-Host '==== 系统 ===='
Write-Host ('计算机名 : ' + $cs.Name)
Write-Host ('当前用户 : ' + $cs.UserName)
Write-Host ('系统版本 : ' + $os.Caption)
Write-Host ('版本号   : ' + $os.Version + '   ' + $os.OSArchitecture)
Write-Host ('系统目录 : ' + $os.SystemDirectory)
Write-Host ''
Write-Host '==== 硬件 ===='
Write-Host ('CPU      : ' + $cpu.Name.Trim())
Write-Host ('核心/线程: ' + $cpu.NumberOfCores + ' / ' + $cpu.NumberOfLogicalProcessors)
Write-Host ('内存     : 共 ' + $memTotalGB + ' GB，当前可用 ' + $memFreeGB + ' GB')
Write-Host ('主板/型号: ' + $cs.Manufacturer + ' ' + $cs.Model)
Write-Host ''
Write-Host '==== 磁盘（本地固定分区）===='
foreach ($d in $disks) {
    $totalGB = 0
    $freeGB = 0
    $pct = 0
    if ($d.Size) { $totalGB = [math]::Round($d.Size / 1GB, 1) }
    if ($d.FreeSpace) { $freeGB = [math]::Round($d.FreeSpace / 1GB, 1) }
    if ($d.Size -gt 0) { $pct = [math]::Round($d.FreeSpace / $d.Size * 100, 0) }
    $bar = ''
    if ($pct -le 10) { $bar = '  << 空间紧张' }
    Write-Host ('   ' + $d.DeviceID + '   总 ' + ([string]$totalGB).PadLeft(6) + ' GB   剩余 ' + ([string]$freeGB).PadLeft(6) + ' GB   ' + $pct + '% 可用' + $bar)
}
Write-Host ''
Write-Host '==== 运行 ===='
$bootText = '未知'
if ($boot) { $bootText = $boot.ToString('yyyy-MM-dd HH:mm') }
Write-Host ('开机于   : ' + $bootText)
Write-Host ('已运行   : ' + $upText)
