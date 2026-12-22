@echo off
rem Usage: call crexx-env.cmd [build-root] [arm64 or x64]
call "%~dp0windows\msvc-env.cmd" "%~2"
if errorlevel 1 exit /b 1
set "_crexx_root=%~dp0build\%VSCMD_ARG_TGT_ARCH%\crexx-llvm"
if /i "%VSCMD_ARG_TGT_ARCH%"=="arm64" if not exist "%_crexx_root%\bin\crexx.exe" set "_crexx_root=%~dp0build\crexx-llvm"
if /i "%VSCMD_ARG_TGT_ARCH%"=="%VSCMD_ARG_HOST_ARCH%" if not exist "%_crexx_root%\bin\crexx.exe" set "_crexx_root=%USERPROFILE%\crexx_release"
if not "%~1"=="" set "_crexx_root=%~f1"
for %%T in (crexx.exe rxc.exe rxas.exe rxlink.exe rxcpack.exe classlib.rxbin) do (
    if not exist "%_crexx_root%\bin\%%T" (
        echo Missing "%_crexx_root%\bin\%%T". Pass the cREXX build root as argument 1. 1>&2
        set "_crexx_root="
        exit /b 1
    )
)
set "CREXX_HOME=%_crexx_root%"
set "CREXX_BIN=%CREXX_HOME%\bin"
if exist "%CREXX_HOME%\..\zlib\include\zlib.h" for %%Z in ("%CREXX_HOME%\..\zlib") do set "ZLIB_ROOT=%%~fZ"
set "PATH=%CREXX_BIN%;%PATH%"
set "_crexx_root="
echo %VSCMD_ARG_TGT_ARCH% native build ready using "%CREXX_BIN%"
exit /b 0
