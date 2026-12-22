@echo off
rem Configure the native MSVC host tools for the requested 64-bit target.
set "_crx_host=%PROCESSOR_ARCHITECTURE%"
if defined PROCESSOR_ARCHITEW6432 set "_crx_host=%PROCESSOR_ARCHITEW6432%"
if /i "%_crx_host%"=="AMD64" set "_crx_host=x64"
if /i "%_crx_host%"=="ARM64" set "_crx_host=arm64"
set "_crx_arch=%~1"
if not defined _crx_arch set "_crx_arch=%_crx_host%"
set "_crx_tools="
if /i "%_crx_arch%"=="arm64" set "_crx_tools=ARM64"
if /i "%_crx_arch%"=="x64" set "_crx_tools=x86.x64"
if not defined _crx_tools (
    echo Expected arm64 or x64. 1>&2
    exit /b 1
)
set "_crx_vs="
for /f "usebackq delims=" %%V in (`"%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.%_crx_tools% -property installationPath`) do set "_crx_vs=%%V"
if not defined _crx_vs (
    echo Visual Studio with %_crx_arch% C++ tools was not found. 1>&2
    exit /b 1
)
call "%_crx_vs%\Common7\Tools\VsDevCmd.bat" -no_logo -arch=%_crx_arch% -host_arch=%_crx_host%
if errorlevel 1 exit /b 1
where cl.exe >nul || exit /b 1
set "_crx_vs="
set "_crx_tools="
set "_crx_arch="
set "_crx_host="
exit /b 0
