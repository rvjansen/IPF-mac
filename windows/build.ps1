param([switch]$TestOnly, [switch]$Run, [switch]$DocumentTests,
      [ValidateSet('Debug','Release')][string]$Configuration = 'Release',
      [string]$OutputDirectory)
$ErrorActionPreference = 'Stop'
$root = Split-Path (Split-Path $PSScriptRoot)
$bin = if ($env:CREXX_BIN) { $env:CREXX_BIN } else { Join-Path $root 'crexx_release\bin' }
$bin = (Resolve-Path $bin).Path
$oldBin = $env:CREXX_BIN
$oldPath = $env:PATH
$env:CREXX_BIN = $bin
$env:PATH = "$env:CREXX_BIN;$env:ProgramFiles\dotnet;$env:PATH"
function Invoke-Checked([string]$Tool, [string[]]$Arguments) {
    & $Tool @Arguments
    if ($LASTEXITCODE) { throw "$Tool failed ($LASTEXITCODE)" }
}
Push-Location $PSScriptRoot
try {
    New-Item -ItemType Directory -Force obj | Out-Null
    foreach ($module in 'inf_reader','boo_reader','boo_layout','pdf_reader','djvu_reader') {
        Invoke-Checked "$bin\rxc.exe" @('-o',"obj/$module","../crexx/$module.crexx")
        Invoke-Checked "$bin\rxas.exe" @("obj/$module.rxas")
    }
    $checks = @('run','--project','tests/ReaderChecks.csproj','-c',$Configuration)
    if ($DocumentTests) {
        Invoke-Checked python @('tests/fixtures.py')
        $checks += @('--','--documents')
    }
    Invoke-Checked dotnet $checks
    if ($TestOnly) { return }
    # Visual Studio includes the PRI resource tasks missing from standalone dotnet build.
    $vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
    $msbuild = & $vswhere -latest -products '*' -requires Microsoft.Component.MSBuild -find 'MSBuild\Current\Bin\arm64\MSBuild.exe' | Select-Object -First 1
    if (!$msbuild) { throw 'Visual Studio ARM64 MSBuild was not found.' }
    $buildArgs = @('CrxView.csproj','/restore',"/p:Configuration=$Configuration",'/p:Platform=ARM64','/verbosity:minimal')
    if ($OutputDirectory) { $buildArgs += "/p:OutDir=$OutputDirectory/" }
    else { $OutputDirectory = "bin\ARM64\$Configuration\net9.0-windows10.0.19041.0\win-arm64" }
    Invoke-Checked $msbuild $buildArgs
    if ($Run) {
        $app = Get-Item (Join-Path $OutputDirectory 'CrxView.exe')
        if (!$app -or !(Test-Path (Join-Path $app.DirectoryName 'inf_reader.rxbin'))) {
            throw 'The viewer or its compiled reader is missing from the output directory.'
        }
        Start-Process -FilePath $app.FullName -WorkingDirectory $app.DirectoryName -WindowStyle Normal
    }
} finally {
    Pop-Location
    $env:PATH = $oldPath
    $env:CREXX_BIN = $oldBin
}
