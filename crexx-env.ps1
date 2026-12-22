# Import the developer environment into this PowerShell process.
param([string]$BuildRoot,
      [ValidateSet('arm64','x64')][string]$Arch = [Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString().ToLowerInvariant(),
      [switch]$CompilerOnly)
$ErrorActionPreference = 'Stop'
if ($CompilerOnly) {
    $command = 'call "{0}\windows\msvc-env.cmd" "{1}"' -f $PSScriptRoot, $Arch
} else {
    if ($BuildRoot) { $BuildRoot = (Resolve-Path -LiteralPath $BuildRoot).Path }
    $command = 'call "{0}\crexx-env.cmd" "{1}" "{2}"' -f $PSScriptRoot, $BuildRoot, $Arch
}
$settings = & $env:ComSpec /d /c "$command && set"
if ($LASTEXITCODE -ne 0) { throw "Toolchain setup failed. $settings" }
foreach ($line in $settings) {
    if ($line -match '^([^=]+)=(.*)$') {
        [Environment]::SetEnvironmentVariable($Matches[1], $Matches[2], 'Process')
    }
}
if ($env:VSCMD_ARG_TGT_ARCH -ne $Arch) { throw "Expected an MSVC $Arch target." }
if (!$CompilerOnly) { Write-Host "$Arch native build ready using $env:CREXX_BIN" }
