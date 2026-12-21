@echo off
rem Run in cmd.exe, or use CALL from another batch file.
rem Keep the environment active in the caller.
set "_crexx_root=%USERPROFILE%\crexx_release"
if not "%~1"=="" set "_crexx_root=%~f1"
for %%T in (crexx.exe rxc.exe rxas.exe rxlink.exe rxcpack.exe classlib.rxbin) do (
    if not exist "%_crexx_root%\bin\%%T" (
        echo Missing "%_crexx_root%\bin\%%T". Pass the cREXX build root as argument 1. 1>&2
        goto failed
    )
)
set "_crexx_vs="
for /f "usebackq delims=" %%V in (`"%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.ARM64 -property installationPath`) do set "_crexx_vs=%%V"
if not defined _crexx_vs (
    echo Visual Studio with ARM64 C++ tools was not found. 1>&2
    goto failed
)
call "%_crexx_vs%\Common7\Tools\VsDevCmd.bat" -no_logo -arch=arm64 -host_arch=arm64
if errorlevel 1 goto failed
where cl.exe >nul || goto failed
set "CREXX_HOME=%_crexx_root%"
set "CREXX_BIN=%CREXX_HOME%\bin"
set "PATH=%CREXX_BIN%;%PATH%"
set "_crexx_root="
set "_crexx_vs="
echo ARM64 native build ready using "%CREXX_BIN%"
exit /b 0

:failed
set "_crexx_root="
set "_crexx_vs="
exit /b 1
