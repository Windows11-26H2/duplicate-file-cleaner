@echo off
setlocal EnableExtensions EnableDelayedExpansion
title 文件哈希校验工具
color 0B

echo ==========================================================================================
echo    文件哈希校验工具
echo    MD5 / SHA1 / SHA256 / SHA512      可拖入单个或多个文件，并可与官方期望哈希值比对
echo ------------------------------------------------------------------------------------------
echo    用法一：把文件（可多选）拖到本 .bat 图标上，程序自动计算。
echo    用法二：双击打开，按提示粘贴文件完整路径（含空格请加英文双引号）后回车。
echo    说明  ：拖拽失败时，请改用用法二粘贴路径。
echo ==========================================================================================
echo.

if not "%~1"=="" goto :RunArgs

set /p "FPATH=请输入文件路径 > "
if not defined FPATH goto :Done
set FPATH=!FPATH:"=!
if exist "!FPATH!" goto :SingleFile
echo.
echo [错误] 找不到文件：!FPATH!
goto :Done

:SingleFile
set /a IDX=1
set "F_1=!FPATH!"
call :DoFile "!FPATH!" !IDX!
goto :AskCompare

:RunArgs
set /a IDX=0
for %%F in (%*) do (
    set /a IDX+=1
    set "F_!IDX!=%%~F"
    call :DoFile "%%~F" !IDX!
)
goto :AskCompare

:DoFile
set "FP=%~1"
if not exist "%~1" (
    echo [跳过] 文件不存在：%~1
    echo.
    exit /b
)
for %%I in ("%~1") do (
    set "FN=%%~nxI"
    set "FS=%%~zI"
    set "FD=%%~dpI"
)
echo ------------------------------------------------------------------------------------------
echo 文件 %~2 : !FN!
echo 目录     : !FD:~0,-1!
echo 大小     : !FS! 字节
echo 正在计算，文件较大时请稍候 ...
echo.
call :HashLine MD5
call :HashLine SHA1
call :HashLine SHA256
call :HashLine SHA512
echo.
exit /b

:HashLine
set "HV="
for /f "skip=1 delims=" %%A in ('%SystemRoot%\System32\certutil.exe -hashfile "!FP!" %~1 2^>nul ^| %SystemRoot%\System32\findstr.exe /v /i "CertUtil"') do set "HV=!HV!%%A"
set "HV=!HV: =!"
if not defined HV (
    echo   %~1 : 计算失败，请确认文件未被占用
    exit /b
)
echo   %~1 : !HV!
exit /b

:AskCompare
if %IDX%==0 goto :Done
echo ==========================================================================================
echo 若要比对：粘贴官方公布的哈希值后回车（32位=MD5  40位=SHA1  64位=SHA256  128位=SHA512）
echo 直接回车则退出。
echo.
set /p "TARGET=期望哈希值 > "
if not defined TARGET goto :Done
set TARGET=!TARGET:"=!
set TARGET=!TARGET: =!
set "S=!TARGET!"
set /a TL=0
:LenLoop
if not defined S goto :LenDone
set "S=!S:~1!"
set /a TL+=1
goto :LenLoop
:LenDone
set "ALGS="
if %TL%==32 set "ALGS=MD5"
if %TL%==40 set "ALGS=SHA1"
if %TL%==64 set "ALGS=SHA256"
if %TL%==128 set "ALGS=SHA512"
if not defined ALGS (
    echo.
    echo [提示] 输入长度为 %TL% 位，不是标准哈希长度，将依次尝试四种算法。
    set "ALGS=MD5 SHA1 SHA256 SHA512"
)
echo.
echo 比对结果：
set /a MATCHCNT=0
for /l %%K in (1,1,%IDX%) do (
    call :CmpOne "!F_%%K!"
)

echo.
echo ==========================================================================================
set /a MISCNT=%IDX%-%MATCHCNT%
if "!MISCNT!"=="0" echo   结论：全部匹配（共 %IDX% 个文件）
if not "!MISCNT!"=="0" echo   结论：%MATCHCNT% 个匹配，!MISCNT! 个不匹配
goto :Done

:CmpOne
set "FP=%~1"
set "FNX=%~nx1"
set "HIT="
set "USEALG="
set "LASTHV="
set "H256="
for %%A in (%ALGS%) do (
    set "HV="
    for /f "skip=1 delims=" %%L in ('%SystemRoot%\System32\certutil.exe -hashfile "!FP!" %%A 2^>nul ^| %SystemRoot%\System32\findstr.exe /v /i "CertUtil"') do set "HV=!HV!%%L"
    set "HV=!HV: =!"
    if /i "!HV!"=="!TARGET!" (
        set "HIT=1"
        set "USEALG=%%A"
    )
    set "LASTHV=!HV!"
    if /i "%%A"=="SHA256" set "H256=!HV!"
)
if defined HIT (
    echo   [匹配]   !FNX!   算法 !USEALG!
    set /a MATCHCNT+=1
) else (
    echo   [不匹配] !FNX!
    echo            期望值：!TARGET!
    if defined H256 (echo            实际值SHA256：!H256!) else (echo            实际值：!LASTHV!)
)
exit /b

:Done
echo.
echo 按任意键退出 ...
pause >nul
endlocal
exit /b 0
