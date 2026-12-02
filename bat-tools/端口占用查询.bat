@echo off
setlocal EnableExtensions EnableDelayedExpansion
title 端口占用查询
color 0A

echo ==============================================================================
echo    端口占用查询 —— 查出某个端口被哪个进程占用
echo ------------------------------------------------------------------------------
echo    用法：双击运行，按提示输入端口（如 8080）。
echo    输出：协议 / 本地地址 / 状态 / PID / 进程名 / 程序路径。
echo    只读查询，不改系统。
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
$port = Read-Host '要查的端口（直接回车退出）'
if (-not $port) { exit }
if ($port -notmatch '^\d+$') { Write-Host '端口必须是纯数字。'; exit }

$netstat = Join-Path $env:SystemRoot 'System32\netstat.exe'
$raw = & $netstat -ano 2>$null

$rows = @()
foreach ($line in $raw) {
    $t = @($line.Trim() -split '\s+')
    if ($t.Count -lt 4) { continue }
    if ($t[0] -ne 'TCP' -and $t[0] -ne 'UDP') { continue }
    $local = $t[1]
    $idx = $local.LastIndexOf(':')
    if ($idx -lt 0) { continue }
    $lp = $local.Substring($idx + 1)
    if ($lp -ne $port) { continue }
    if ($t[0] -eq 'UDP') {
        if ($t.Count -lt 4) { continue }
        $state = '-'
        $pidStr = $t[3]
        $foreign = $t[2]
    } else {
        if ($t.Count -lt 5) { continue }
        $state = $t[3]
        $pidStr = $t[4]
        $foreign = $t[2]
    }
    $rows += [pscustomobject]@{ Proto = $t[0]; Local = $local; Foreign = $foreign; State = $state; Pid = $pidStr }
}

Write-Host ''
if ($rows.Count -eq 0) {
    Write-Host ('端口 ' + $port + ' 当前没有被任何进程占用。')
    exit
}

Write-Host ('端口 ' + $port + ' 共 ' + $rows.Count + ' 条占用记录：')
Write-Host ''
$seen = @{}
foreach ($r in $rows) {
    $pname = '-'
    $ppath = ''
    if (-not $seen.ContainsKey($r.Pid)) {
        $proc = Get-Process -Id ([int]$r.Pid) -ErrorAction SilentlyContinue
        if ($proc) {
            $pname = $proc.ProcessName
            $ppath = $proc.Path
            if (-not $ppath) { $ppath = '（路径无权限读取）' }
        } else {
            $pname = '（进程已退出或系统进程）'
        }
        $seen[$r.Pid] = [pscustomobject]@{ Name = $pname; Path = $ppath }
    } else {
        $pname = $seen[$r.Pid].Name
        $ppath = $seen[$r.Pid].Path
    }
    Write-Host ('   ' + $r.Proto + '  ' + $r.Local + '  ->  ' + $r.Foreign + '  [' + $r.State + ']')
    Write-Host ('        PID ' + $r.Pid + '   进程：' + $pname)
    if ($ppath) { Write-Host ('        路径：' + $ppath) }
}

Write-Host ''
Write-Host '提示：结束该进程可用任务管理器，或在管理员窗口执行 taskkill /PID <PID> /F'
