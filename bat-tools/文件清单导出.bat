@echo off
setlocal EnableExtensions EnableDelayedExpansion
title 文件清单导出（CSV，Excel 可直接打开）
color 0A

echo ==============================================================================
echo    文件清单导出 —— 生成 CSV（文件名 / 相对路径 / 大小 / 修改时间 / 创建时间）
echo ------------------------------------------------------------------------------
echo    用法：把文件夹拖到本 .bat 图标上。
echo    可选：只导顶层文件，或含所有子文件夹。
echo    输出：在该文件夹内生成 文件清单_日期_时间.csv（UTF-8 带 BOM，Excel 中文不乱码）
echo ==============================================================================
echo.

if "%~1"=="" goto :NoArg
if not exist "%~1\" goto :NotDir
set "TARGETDIR=%~1"
goto :Run

:NoArg
echo 请把要导出清单的文件夹拖到本程序图标上再运行。
goto :End

:NotDir
echo [错误] 拖入的不是文件夹：%~1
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
$dir = $env:TARGETDIR
Write-Host ('目录：' + $dir)
$a = Read-Host '是否包含子文件夹？1 = 只要顶层   2 = 包含所有子目录（直接回车 = 2）'
if ($a -eq '1') { $rec = $false } else { $rec = $true }

if ($rec) {
    $items = @(Get-ChildItem -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue | Where-Object { -not $_.PSIsContainer })
} else {
    $items = @(Get-ChildItem -LiteralPath $dir -Force | Where-Object { -not $_.PSIsContainer })
}
if ($items.Count -eq 0) { Write-Host '没有找到文件。'; exit }

$rows = foreach ($f in $items) {
    [pscustomobject]@{
        '文件名'   = $f.Name
        '相对路径' = $f.FullName.Replace($dir, '').TrimStart('\')
        '大小字节' = $f.Length
        '大小KB'   = [math]::Round($f.Length / 1024, 1)
        '修改时间' = $f.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss')
        '创建时间' = $f.CreationTime.ToString('yyyy-MM-dd HH:mm:ss')
    }
}

$csv = Join-Path $dir ('文件清单_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '.csv')
$text = (($rows | ConvertTo-Csv -NoTypeInformation) -join "`r`n")
[System.IO.File]::WriteAllText($csv, $text, (New-Object System.Text.UTF8Encoding($true)))

$totalSize = ($items | Measure-Object Length -Sum).Sum
Write-Host ''
Write-Host ('已导出 ' + $items.Count + ' 条，合计 ' + [math]::Round($totalSize / 1MB, 2) + ' MB')
Write-Host ('文件位置：' + $csv)
Write-Host ''
Write-Host '前 8 行预览：'
$previewLines = ($text -split "`r`n" | Select-Object -First 9)
foreach ($l in $previewLines) { Write-Host ('   ' + $l) }
