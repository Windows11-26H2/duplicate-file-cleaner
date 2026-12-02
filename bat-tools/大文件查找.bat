@echo off
setlocal EnableExtensions EnableDelayedExpansion
title 大文件查找
color 0A

echo ==============================================================================
echo    大文件查找 —— 找出超过指定大小的文件，按大小排序
echo ------------------------------------------------------------------------------
echo    用法：把文件夹或磁盘根目录（如 D:\）拖到本 .bat 图标上。
echo    输入阈值（MB），程序会递归扫描，列出前 20 个并导出 CSV 明细到桌面。
echo    只读扫描，不删除、不移动任何文件。
echo ==============================================================================
echo.

if "%~1"=="" goto :NoArg
if not exist "%~1" goto :NotExist
set "TARGETDIR=%~1"
goto :Run

:NoArg
echo 请把要扫描的文件夹或磁盘拖到本程序图标上再运行。
goto :End

:NotExist
echo [错误] 路径不存在：%~1
goto :End

:Run
%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$s=(Get-Content -LiteralPath '%~f0' -Encoding Default) -join [char]10; iex ($s -replace '(?s)^.*?#PSSTART#\r?\n','')"

:End
echo.
echo 按任意键退出 ...
pause >nul
endlocal
exit /b 0

#PSSTART#
try { [Console]::OutputEncoding = [System.Text.Encoding]::GetEncoding(936) } catch {}
$root = $env:TARGETDIR
Write-Host ('扫描范围：' + $root)
$mb = Read-Host '大小阈值（MB），直接回车用 500'
if (-not $mb) { $mb = 500 }
if ($mb -notmatch '^\d+(\.\d+)?$') { Write-Host '阈值必须是数字。'; exit }
$mb = [double]$mb
Write-Host ''
Write-Host ('开始扫描大于 ' + $mb + ' MB 的文件，磁盘大时会比较慢，请等它跑完 ...')

$start = Get-Date
$hits = @(Get-ChildItem -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue | Where-Object { -not $_.PSIsContainer } |
    Where-Object { $_.Length -ge ($mb * 1MB) } |
    Sort-Object Length -Descending)
$cost = ((Get-Date) - $start).TotalSeconds

Write-Host ''
if ($hits.Count -eq 0) {
    Write-Host ('扫描完成（用时 ' + [math]::Round($cost,1) + ' 秒）：没有超过 ' + $mb + ' MB 的文件。')
    exit
}

$total = ($hits | Measure-Object Length -Sum).Sum
$totalText = if ($total -ge 1GB) { [string][math]::Round($total / 1GB, 2) + ' GB' } else { [string][math]::Round($total / 1MB, 1) + ' MB' }
Write-Host ('扫描完成（用时 ' + [math]::Round($cost,1) + ' 秒）：找到 ' + $hits.Count + ' 个，合计 ' + $totalText)
Write-Host ''
Write-Host '前 20 个（按大小降序）：'
$top = $hits | Select-Object -First 20
foreach ($h in $top) {
    $sz = ([string][math]::Round($h.Length / 1MB, 1)).PadLeft(9)
    Write-Host ('   ' + $sz + ' MB   ' + $h.FullName)
}
if ($hits.Count -gt 20) { Write-Host ('   …… 其余 ' + ($hits.Count - 20) + ' 个见 CSV') }

$rows = $hits | ForEach-Object {
    [pscustomobject]@{
        '大小MB'   = [math]::Round($_.Length / 1MB, 1)
        '完整路径' = $_.FullName
        '修改时间' = $_.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss')
    }
}
$csv = Join-Path ([Environment]::GetFolderPath('Desktop')) ('大文件清单_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '.csv')
$text = (($rows | ConvertTo-Csv -NoTypeInformation) -join "`r`n")
[System.IO.File]::WriteAllText($csv, $text, (New-Object System.Text.UTF8Encoding($true)))
Write-Host ''
Write-Host ('明细已导出：' + $csv)
