param([switch]$TestOnly, [switch]$Run, [switch]$DocumentTests,
      [ValidateSet('arm64','x64')][string]$Arch = [Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString(),
      [string]$Python = 'python',
      [ValidateSet('Debug','Release')][string]$Configuration = 'Release',
      [string]$OutputDirectory, [string]$EnginePath)
$ErrorActionPreference = 'Stop'
$Arch = $Arch.ToLowerInvariant()
$platform = if ($Arch -eq 'arm64') { 'ARM64' } else { 'x64' }
$hostArch = [Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString()
$msbuildHost = if ($hostArch -eq 'Arm64') { 'arm64' } else { 'amd64' }
function Invoke-Checked([string]$Tool, [string[]]$Arguments) {
    & $Tool @Arguments
    if ($LASTEXITCODE) { throw "$Tool failed ($LASTEXITCODE)" }
}
function Assert-TargetMachine([string]$File) {
    # Check the PE machine field before loading or shipping a native binary.
    $reader = [IO.BinaryReader]::new([IO.File]::OpenRead($File))
    try {
        $reader.BaseStream.Position = 0x3c
        $reader.BaseStream.Position = $reader.ReadUInt32()
        $expected = if ($Arch -eq 'x64') { 0x8664 } else { 0xaa64 }
        if ($reader.ReadUInt32() -ne 0x4550 -or $reader.ReadUInt16() -ne $expected) {
            throw "$File is not a Windows $Arch binary."
        }
    } finally { $reader.Dispose() }
}
if (!$EnginePath) {
    # Keep MSVC and cREXX build variables out of the viewer process.
    $hostPath = (Get-Process -Id $PID).Path
    Invoke-Checked $hostPath @('-NoProfile','-File',"$PSScriptRoot\build-engine.ps1",'-Arch',$Arch)
    $EnginePath = "$PSScriptRoot\..\build\$Arch\native\bin\crxview_engine.dll"
}
$EnginePath = (Resolve-Path -LiteralPath $EnginePath).Path
Assert-TargetMachine $EnginePath
Push-Location $PSScriptRoot
try {
    $checks = @('run','--project','tests/ReaderChecks.csproj','-c',$Configuration,
        '--runtime',"win-$Arch","-p:Platform=$platform","-p:CrxEnginePath=$EnginePath")
    if ($DocumentTests) {
        Invoke-Checked $Python @('tests/fixtures.py')
        $checks += @('--','--documents')
    }
    Invoke-Checked "$env:ProgramFiles\dotnet\dotnet.exe" $checks
    if ($TestOnly) { return }
    # Visual Studio includes the PRI resource tasks missing from standalone dotnet build.
    $vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
    $msbuild = & $vswhere -latest -products '*' -requires Microsoft.Component.MSBuild -find "MSBuild\Current\Bin\$msbuildHost\MSBuild.exe" | Select-Object -First 1
    if (!$msbuild) { throw "Visual Studio $msbuildHost MSBuild was not found." }
    $buildArgs = @('CrxView.csproj','/restore',"/p:Configuration=$Configuration","/p:Platform=$platform",'/verbosity:minimal',"/p:CrxEnginePath=$EnginePath")
    if ($OutputDirectory) { $buildArgs += "/p:OutDir=$OutputDirectory/" }
    else { $OutputDirectory = "bin\$platform\$Configuration\net9.0-windows10.0.19041.0\win-$Arch" }
    $oldPath = $env:PATH
    try {
        $env:PATH = "$env:ProgramFiles\dotnet;$oldPath"
        Invoke-Checked $msbuild $buildArgs
    } finally { $env:PATH = $oldPath }
    $app = Get-Item (Join-Path $OutputDirectory 'CrxView.exe')
    Assert-TargetMachine $app.FullName
    Assert-TargetMachine (Join-Path $app.DirectoryName 'crxview_engine.dll')
    Assert-TargetMachine (Join-Path $app.DirectoryName 'coreclr.dll')
    Assert-TargetMachine (Join-Path $app.DirectoryName 'hostfxr.dll')
    $compiler = Join-Path (Split-Path $EnginePath) 'rxipfc.exe'
    Invoke-Checked $compiler @('--utf8', "$PSScriptRoot\..\README.ipf", (Join-Path $app.DirectoryName 'README.inf'))
    if ($Run) {
        Start-Process -FilePath $app.FullName -WorkingDirectory $app.DirectoryName -WindowStyle Normal
    }
} finally {
    Pop-Location
}
