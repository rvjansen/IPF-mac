# Standalone PowerShell entry point. The CMake viewer target passes its DLL directly.
param([Parameter(Mandatory)][ValidateSet('arm64','x64')][string]$Arch)
$ErrorActionPreference = 'Stop'
Set-Location (Split-Path $PSScriptRoot)
$base = "$PWD\build\$Arch"
$build = if ($env:CREXX_BIN -and $env:VSCMD_ARG_TGT_ARCH -eq $Arch) { Split-Path $env:CREXX_BIN }
& .\crexx-env.ps1 -BuildRoot $build -Arch $Arch
$options = @('-G','Ninja','-DCMAKE_BUILD_TYPE=Release','-DCRXVIEW_ENGINE=ON','-DCRXVIEW_VIEWER=ON',"-DCREXX_BIN=$env:CREXX_BIN")
if ($env:ZLIB_ROOT) {
    $options += "-DZLIB_ROOT=$env:ZLIB_ROOT"
}
cmake -S . -B "$base/native" @options
if ($LASTEXITCODE) { exit $LASTEXITCODE }
cmake --build "$base/native" --target crxview_engine rxipfc
exit $LASTEXITCODE
