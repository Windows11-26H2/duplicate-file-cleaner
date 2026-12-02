@echo off
setlocal EnableExtensions EnableDelayedExpansion
title 定时关机 / 重启
color 0C

echo ==============================================================================
echo    定时关机 / 重启
echo ------------------------------------------------------------------------------
echo    1 = 定时关机    2 = 定时重启    3 = 取消已设定的关机/重启
echo    必须至少 20 秒后执行；设定后会立刻开始倒计时，可以用 3 取消。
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
$sd = Join-Path $env:SystemRoot 'System32\shutdown.exe'

Write-Host '请选择：'
Write-Host '   1 = 定时关机'
Write-Host '   2 = 定时重启'
Write-Host '   3 = 取消已设定的关机/重启'
Write-Host '   0 = 退出'
$m = Read-Host '输入编号'

if ($m -eq '0' -or $m -eq '') { exit }

if ($m -eq '3') {
    $msg = & $sd -a 2>&1
    Write-Host ''
    if ($LASTEXITCODE -eq 0) {
        Write-Host '已取消当前计划中的关机/重启。'
    } else {
        Write-Host '当前没有可取消的关机/重启计划。'
    }
    exit
}

if ($m -ne '1' -and $m -ne '2') {
    Write-Host '输入无效。'
    exit
}

$min = Read-Host '多少分钟后执行（可填小数，如 1.5）'
if ($min -notmatch '^\d+(\.\d+)?$') {
    Write-Host '请输入数字分钟。'
    exit
}
$sec = [int]([double]$min * 60)
if ($sec -lt 20) {
    Write-Host '时间太短：系统要求至少 20 秒。'
    exit
}

if ($m -eq '1') {
    $what = '关机'
    $r = & $sd -s -t $sec 2>&1
} else {
    $what = '重启'
    $r = & $sd -r -t $sec 2>&1
}

Write-Host ''
if ($LASTEXITCODE -eq 0) {
    Write-Host ('已设定：' + $min + ' 分钟后' + $what + '（系统会弹出倒计时提示框）。')
    Write-Host '要取消：重新运行本程序选 3，或在命令提示符执行 shutdown /a'
} else {
    Write-Host ('设定失败：' + ($r -join ' '))
}
