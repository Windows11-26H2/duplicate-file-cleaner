@echo off
setlocal EnableExtensions
title 按日期分类（仅移动，不复制）
color 0E

echo ================================================================================
echo    按日期分类工具 —— 只移动，不复制
echo --------------------------------------------------------------------------------
echo    用法：把要整理的文件夹拖到本 .bat 图标上（一次一个）。
echo    规则：1) 只处理该文件夹的顶层文件，子文件夹内部不动；
echo          2) 日期取「创建时间」和「修改时间」里较早的那一天；
echo          3) 自动分到 年-月-日 子文件夹，如 2024-03-15；
echo          4) 先列清单，你按 Y 确认后才真正移动；重名自动加 (1)(2) 不覆盖。
echo ================================================================================
echo.

if "%~1"=="" goto :NoArg
if not exist "%~1" goto :NotFound
if not exist "%~1\" goto :NotDir
set "SORTDIR=%~1"
goto :Run

:NoArg
echo 请把要整理的文件夹拖到本程序图标上再运行。
goto :End

:NotDir
echo [错误] 拖入的不是文件夹：%~1
goto :End

:NotFound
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
$dir = $env:SORTDIR
Write-Host ('目标文件夹：' + $dir)
Write-Host '规则：仅顶层文件；按创建时间/修改时间中较早的一天分到 年-月-日 子文件夹；只移动，不复制。'
Write-Host ''

$all = @(Get-ChildItem -LiteralPath $dir -Force -ErrorAction SilentlyContinue | Where-Object { -not $_.PSIsContainer })
$hidden = 0
$files = @()
foreach ($f in $all) {
    if ($f.Attributes -band [System.IO.FileAttributes]::Hidden) { $hidden++; continue }
    if ($f.Attributes -band [System.IO.FileAttributes]::System) { $hidden++; continue }
    $files += $f
}

if ($files.Count -eq 0) {
    if ($hidden -gt 0) {
        Write-Host ('没有可移动的普通文件（跳过隐藏/系统文件 ' + $hidden + ' 个）。')
    } else {
        Write-Host '这个文件夹顶层没有文件，无需处理。'
    }
    exit
}

$plan = New-Object System.Collections.ArrayList
foreach ($f in $files) {
    $t1 = $f.CreationTime
    $t2 = $f.LastWriteTime
    if ($t2 -lt $t1) { $d = $t2 } else { $d = $t1 }
    [void]$plan.Add([pscustomobject]@{ Name = $f.Name; Full = $f.FullName; Day = $d.ToString('yyyy-MM-dd') })
}

$byDay = $plan | Group-Object Day | Sort-Object Name
Write-Host ('将要处理 ' + $plan.Count + ' 个文件，分到 ' + $byDay.Count + ' 个日期文件夹：')
foreach ($g in $byDay) { Write-Host ('   ' + $g.Name + '   ' + $g.Count + ' 个') }
Write-Host ''
Write-Host '明细预览（最多列 50 条）：'
$shown = 0
foreach ($p in $plan) {
    if ($shown -ge 50) { break }
    Write-Host ('   ' + $p.Name + '   ->   ' + $p.Day + '\')
    $shown++
}
if ($plan.Count -gt 50) { Write-Host ('   …… 另有 ' + ($plan.Count - 50) + ' 个未列出') }
if ($hidden -gt 0) { Write-Host ('   （另有 ' + $hidden + ' 个隐藏/系统文件会被跳过）') }
Write-Host ''

$ans = Read-Host '确认开始移动？输入 Y 回车继续，其他任意输入取消'
if ($ans -ne 'Y' -and $ans -ne 'y') {
    Write-Host '已取消，未移动任何文件。'
    exit
}

$ok = 0
$mk = 0
$fail = 0
foreach ($p in $plan) {
    $td = Join-Path $dir $p.Day
    if (-not (Test-Path -LiteralPath $td)) {
        New-Item -ItemType Directory -Path $td -Force | Out-Null
        $mk++
    }
    $dest = Join-Path $td $p.Name
    if (Test-Path -LiteralPath $dest) {
        $bn = [System.IO.Path]::GetFileNameWithoutExtension($p.Name)
        $ex = [System.IO.Path]::GetExtension($p.Name)
        $k = 1
        do {
            $dest = Join-Path $td ($bn + ' (' + $k + ')' + $ex)
            $k++
        } while (Test-Path -LiteralPath $dest)
    }
    try {
        Move-Item -LiteralPath $p.Full -Destination $dest -ErrorAction Stop
        $ok++
    } catch {
        $fail++
        Write-Host ('   [失败] ' + $p.Name + ' : ' + $_.Exception.Message)
    }
}

Write-Host ''
Write-Host ('完成：移动成功 ' + $ok + ' 个，新建日期文件夹 ' + $mk + ' 个，失败 ' + $fail + ' 个，跳过隐藏/系统 ' + $hidden + ' 个。')
