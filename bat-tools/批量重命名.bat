@echo off
setlocal EnableExtensions EnableDelayedExpansion
title 批量重命名（先预览再执行）
color 0A

echo ==============================================================================
echo    批量重命名工具 —— 先列出「旧名 -^> 新名」，按 Y 才动手
echo ------------------------------------------------------------------------------
echo    用法：把文件夹拖到本 .bat 图标上。
echo    支持：加前缀 / 加后缀 / 统一基础名+序号 / 查找替换
echo    只处理该文件夹顶层文件；重名或非法文件名会直接中止，不改动任何文件。
echo ==============================================================================
echo.

if "%~1"=="" goto :NoArg
if not exist "%~1\" goto :NotDir
set "TARGETDIR=%~1"
goto :Run

:NoArg
echo 请把要重命名的文件夹拖到本程序图标上再运行。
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
$files = @(Get-ChildItem -LiteralPath $dir -Force | Where-Object { -not $_.PSIsContainer } | Where-Object {
    -not ($_.Attributes -band [System.IO.FileAttributes]::Hidden) -and -not ($_.Attributes -band [System.IO.FileAttributes]::System)
})
if ($files.Count -eq 0) { Write-Host '这个文件夹顶层没有可处理的普通文件。'; exit }

Write-Host ('目录：' + $dir)
Write-Host ('顶层文件：' + $files.Count + ' 个')
Write-Host ''
Write-Host '请选择方式：'
Write-Host '   1 = 加前缀'
Write-Host '   2 = 加后缀（放在扩展名前面）'
Write-Host '   3 = 统一基础名 + 序号，如 照片_001.jpg'
Write-Host '   4 = 查找替换文件名中的文字'
Write-Host '   0 = 退出'
$mode = Read-Host '输入编号'
if ($mode -eq '0') { exit }

$map = @()
if ($mode -eq '1') {
    $p = Read-Host '输入前缀（如 2026_）'
    foreach ($f in $files) { $map += [pscustomobject]@{ Old = $f.Name; New = ($p + $f.Name) } }
} elseif ($mode -eq '2') {
    $s = Read-Host '输入后缀（如 _备份）'
    foreach ($f in $files) { $map += [pscustomobject]@{ Old = $f.Name; New = ($f.BaseName + $s + $f.Extension) } }
} elseif ($mode -eq '3') {
    $b = Read-Host '输入基础名（如 照片）'
    $w = Read-Host '序号位数，回车默认 3'
    if (-not $w) { $w = 3 }
    $w = [int]$w
    $i = 1
    foreach ($f in $files) {
        $num = ([string]$i).PadLeft($w, '0')
        $map += [pscustomobject]@{ Old = $f.Name; New = ($b + '_' + $num + $f.Extension) }
        $i++
    }
} elseif ($mode -eq '4') {
    $a = Read-Host '要查找的文字'
    $b2 = Read-Host '替换成什么（留空表示删除）'
    if (-not $a) { Write-Host '查找内容不能为空。'; exit }
    foreach ($f in $files) {
        if ($f.Name.Contains($a)) {
            $map += [pscustomobject]@{ Old = $f.Name; New = ($f.BaseName.Replace($a, [string]$b2) + $f.Extension) }
        }
    }
    if ($map.Count -eq 0) { Write-Host '没有任何文件名包含这段文字。'; exit }
} else {
    Write-Host '输入无效。'
    exit
}

Write-Host ''
Write-Host '==== 预览 ===='
$change = 0
foreach ($m in $map) {
    if ($m.New -eq $m.Old) { Write-Host ('   ' + $m.Old + '   (不变)') }
    else { Write-Host ('   ' + $m.Old + '   ->   ' + $m.New); $change++ }
}
if ($change -eq 0) { Write-Host '所有名字都不会变化，无需执行。'; exit }

Write-Host ''
$bad = 0
foreach ($m in $map) {
    if ($m.New -eq $m.Old) { continue }
    if ($m.New.IndexOfAny([System.IO.Path]::GetInvalidFileNameChars()) -ge 0) {
        Write-Host ('   [非法] 名字含非法字符：' + $m.New)
        $bad++
        continue
    }
    if (Test-Path -LiteralPath (Join-Path $dir $m.New)) {
        Write-Host ('   [冲突] 目标已存在：' + $m.New)
        $bad++
    }
}
if ($bad -gt 0) {
    Write-Host ('发现 ' + $bad + ' 处冲突/非法名，已中止，未改动任何文件。')
    exit
}

$ans = Read-Host '确认执行重命名？输入 Y 继续，其他任意输入取消'
if ($ans -ne 'Y' -and $ans -ne 'y') { Write-Host '已取消，未改动任何文件。'; exit }

$ok = 0
$fail = 0
foreach ($m in $map) {
    if ($m.New -eq $m.Old) { continue }
    try {
        Rename-Item -LiteralPath (Join-Path $dir $m.Old) -NewName $m.New -ErrorAction Stop
        $ok++
    } catch {
        $fail++
        Write-Host ('   [失败] ' + $m.Old + ' : ' + $_.Exception.Message)
    }
}
Write-Host ''
Write-Host ('完成：改名成功 ' + $ok + ' 个，失败 ' + $fail + ' 个。')
