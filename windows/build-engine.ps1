# Standalone PowerShell entry point. The CMake viewer target passes its DLL directly.
$ErrorActionPreference = 'Stop'
Set-Location (Split-Path $PSScriptRoot)
$build = if ($env:CREXX_BIN) { Split-Path $env:CREXX_BIN } else { 'build\crexx-llvm' }
& .\crexx-env.ps1 $build
$options = @('-G','Ninja','-DCMAKE_BUILD_TYPE=Release','-DCRXVIEW_ENGINE=ON',"-DCREXX_BIN=$env:CREXX_BIN")
if (!$env:ZLIB_ROOT -and (Test-Path build/zlib/include/zlib.h)) {
    $options += "-DZLIB_ROOT=$PWD/build/zlib"
}
cmake -S . -B build/native @options
if ($LASTEXITCODE) { exit $LASTEXITCODE }
cmake --build build/native --target crxview_engine
exit $LASTEXITCODE
