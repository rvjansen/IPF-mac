param([switch]$TestOnly, [switch]$Run, [switch]$DocumentTests,
      [ValidateSet('Debug','Release')][string]$Configuration = 'Release',
      [string]$OutputDirectory, [string]$EnginePath)
$ErrorActionPreference = 'Stop'
function Invoke-Checked([string]$Tool, [string[]]$Arguments) {
    & $Tool @Arguments
    if ($LASTEXITCODE) { throw "$Tool failed ($LASTEXITCODE)" }
}
if (!$EnginePath) {
    # Keep MSVC and cREXX build variables out of the viewer process.
    $hostPath = (Get-Process -Id $PID).Path
    Invoke-Checked $hostPath @('-NoProfile','-File',"$PSScriptRoot\build-engine.ps1")
    $EnginePath = "$PSScriptRoot\..\build\native\bin\crxview_engine.dll"
}
$EnginePath = (Resolve-Path -LiteralPath $EnginePath).Path
Push-Location $PSScriptRoot
try {
    $checks = @('run','--project','tests/ReaderChecks.csproj','-c',$Configuration,"-p:CrxEnginePath=$EnginePath")
    if ($DocumentTests) {
        Invoke-Checked python @('tests/fixtures.py')
        $checks += @('--','--documents')
    }
    Invoke-Checked "$env:ProgramFiles\dotnet\dotnet.exe" $checks
    if ($TestOnly) { return }
    # Visual Studio includes the PRI resource tasks missing from standalone dotnet build.
    $vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
    $msbuild = & $vswhere -latest -products '*' -requires Microsoft.Component.MSBuild -find 'MSBuild\Current\Bin\arm64\MSBuild.exe' | Select-Object -First 1
    if (!$msbuild) { throw 'Visual Studio ARM64 MSBuild was not found.' }
    $buildArgs = @('CrxView.csproj','/restore',"/p:Configuration=$Configuration",'/p:Platform=ARM64','/verbosity:minimal',"/p:CrxEnginePath=$EnginePath")
    if ($OutputDirectory) { $buildArgs += "/p:OutDir=$OutputDirectory/" }
    else { $OutputDirectory = "bin\ARM64\$Configuration\net9.0-windows10.0.19041.0\win-arm64" }
    $oldPath = $env:PATH
    try {
        $env:PATH = "$env:ProgramFiles\dotnet;$oldPath"
        Invoke-Checked $msbuild $buildArgs
    } finally { $env:PATH = $oldPath }
    if ($Run) {
        $app = Get-Item (Join-Path $OutputDirectory 'CrxView.exe')
        if (!(Test-Path (Join-Path $app.DirectoryName 'crxview_engine.dll'))) {
            throw 'The native engine is missing from the output directory.'
        }
        Start-Process -FilePath $app.FullName -WorkingDirectory $app.DirectoryName -WindowStyle Normal
    }
} finally {
    Pop-Location
}
