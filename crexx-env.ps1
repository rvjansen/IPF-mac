# Import the batch file's environment into this PowerShell process.
$settings = & $env:ComSpec /d /c ('call "{0}\crexx-env.cmd" && set' -f $PSScriptRoot)
if ($LASTEXITCODE -ne 0) { throw "cREXX setup failed. $settings" }
foreach ($line in $settings) {
    if ($line -match '^([^=]+)=(.*)$') {
        [Environment]::SetEnvironmentVariable($Matches[1], $Matches[2], 'Process')
    }
}
Write-Host "ARM64 native build ready using $env:CREXX_BIN"
