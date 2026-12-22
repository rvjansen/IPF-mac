# Build an isolated Windows toolchain and viewer. Run from a normal PowerShell session.
param(
    [ValidateSet('arm64','x64')][string]$Arch = [Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString(),
    [string]$CrexxSource,
    [ValidateRange(1,128)][int]$Jobs = 8,
    [switch]$PrepareOnly
)
$ErrorActionPreference = 'Stop'
$Arch = $Arch.ToLowerInvariant()
$hostArch = [Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString().ToLowerInvariant()
if ($Arch -eq 'arm64' -and $hostArch -ne 'arm64') {
    throw 'The cREXX build runs the target tools. Building ARM64 requires Windows on ARM64.'
}
if ($CrexxSource) { $CrexxSource = (Resolve-Path -LiteralPath $CrexxSource).Path }
$repo = Split-Path $PSScriptRoot
$base = Join-Path $repo "build\$Arch"
$llvm = "$base\llvm20"
$toolchain = "$base\crexx-llvm"
$native = "$base\native"

function Invoke-BuildTool([string]$Tool, [string[]]$Arguments) {
    & $Tool @Arguments
    if ($LASTEXITCODE) { throw "$Tool failed with exit code $LASTEXITCODE" }
}

function Get-PinnedSource([string]$Path, [string]$Url, [string]$Commit) {
    if (!(Test-Path "$Path\.git")) {
        if (Test-Path $Path) { throw "Cannot initialize a checkout in existing directory $Path" }
        Invoke-BuildTool git @('init','--quiet',$Path)
    }
    $head = git -C $Path rev-parse --verify --quiet HEAD
    if (!$head) {
        Invoke-BuildTool git @('-C',$Path,'fetch','--depth','1',$Url,$Commit)
        Invoke-BuildTool git @('-C',$Path,'checkout','--detach',$Commit)
    } elseif ($head -ne $Commit) {
        throw "$Path contains $head. Expected $Commit. Use a clean dependency directory."
    }
}

function Install-LlvmSdk {
    $triple = 'x86_64'
    $hash = 'f229769f11d6a6edc8ada599c0cda964b7dee6ab1a08c6cf9dd7f513e85b107f'
    $diaArch = 'amd64'
    if ($Arch -eq 'arm64') {
        $triple = 'aarch64'
        $hash = '0df3e81e8fe26370dd2b60b9e009d81cd130d3fdc41b257434aa663c5d9f0c13'
        $diaArch = 'arm64'
    }
    $archive = "$base\llvm20.tar.xz"
    $stamp = "$llvm\.verified"
    if (!(Test-Path $stamp) -or (Get-Content $stamp -Raw).Trim() -ne $hash -or
        !(Test-Path "$llvm\lib\cmake\llvm\LLVMConfig.cmake")) {
        $url = "https://github.com/llvm/llvm-project/releases/download/llvmorg-20.1.8/clang%2Bllvm-20.1.8-$triple-pc-windows-msvc.tar.xz"
        if (!(Test-Path $archive) -or (Get-FileHash $archive).Hash -ne $hash) {
            Invoke-BuildTool curl.exe @('-fSL','--retry','3','-o',"$archive.part",$url)
            if ((Get-FileHash "$archive.part").Hash -ne $hash) { throw "LLVM $Arch checksum mismatch" }
            Move-Item -LiteralPath "$archive.part" -Destination $archive -Force
        }
        New-Item -ItemType Directory -Force $llvm | Out-Null
        Invoke-BuildTool tar.exe @('-xf',$archive,'-C',$llvm,'--strip-components','1')
        Set-Content $stamp $hash -Encoding ascii
    }
    # The LLVM Windows SDK records an absolute path on its build machine.
    $dia = (Resolve-Path "$env:VSINSTALLDIR\DIA SDK\lib\$diaArch\diaguids.lib").Path.Replace('\','/')
    $exports = "$llvm\lib\cmake\llvm\LLVMExports.cmake"
    $old = [IO.File]::ReadAllText($exports)
    $new = $old -replace '[A-Za-z]:/[^;"]*?/diaguids\.lib', $dia
    if ($new -cne $old) { [IO.File]::WriteAllText($exports, $new) }
}

Push-Location $repo
try {
    & .\crexx-env.ps1 -Arch $Arch -CompilerOnly
    foreach ($tool in 'git','cmake','ninja','curl.exe','tar.exe','python') { Get-Command $tool | Out-Null }
    $python = python -c 'import sys; print(sys.executable)'
    if ($LASTEXITCODE -or !$python) { throw 'Python 3 is required on PATH.' }
    $dotnet = "$env:ProgramFiles\dotnet"
    $runtime = if ($hostArch -eq $Arch) { $dotnet } else { "$dotnet\$Arch" }
    if (!(& "$dotnet\dotnet.exe" --list-sdks | Where-Object { $_ -match '^9\.' })) {
        throw "Install the .NET 9 SDK for $hostArch."
    }
    if (!(Test-Path "$runtime\shared\Microsoft.NETCore.App\9.*")) { throw "Install the .NET 9 runtime for $Arch." }
    New-Item -ItemType Directory -Force $base | Out-Null
    Write-Host "Building $Arch on $hostArch in $base"
    Install-LlvmSdk
    # A previous invocation may have used a local -CrexxSource checkout.
    if (!$CrexxSource -and (Test-Path "$toolchain\CMakeCache.txt")) {
        $entry = Select-String '^CMAKE_HOME_DIRECTORY:INTERNAL=' "$toolchain\CMakeCache.txt"
        if ($entry) { $CrexxSource = $entry.Line.Split('=', 2)[1] }
    }
    if (!$CrexxSource) {
        $CrexxSource = "$base\crexx-source"
        Get-PinnedSource $CrexxSource 'https://github.com/rvjansen/CREXX.git' (Get-Content 'crexx/revision.txt' -Raw).Trim()
    }
    Get-PinnedSource "$base\zlib-source" 'https://github.com/madler/zlib.git' '51b7f2abdade71cd9bb0e7a373ef2610ec6f9daf'
    $common = @('-G','Ninja','-DCMAKE_BUILD_TYPE=Release','-DCMAKE_MSVC_RUNTIME_LIBRARY=MultiThreaded')
    $env:ZLIB_ROOT = "$base\zlib"
    Invoke-BuildTool cmake ($common + @('-S',"$base\zlib-source",'-B',"$base\zlib-obj",
        '-DCMAKE_POLICY_DEFAULT_CMP0091=NEW','-DZLIB_BUILD_EXAMPLES=OFF',"-DCMAKE_INSTALL_PREFIX=$env:ZLIB_ROOT"))
    Invoke-BuildTool cmake @('--build',"$base\zlib-obj",'--parallel',$Jobs,'--target','install')
    if ($PrepareOnly) { return }

    $env:CREXX_HOME = $toolchain
    $env:CREXX_BIN = "$toolchain\bin"
    $env:CREXX_SRC = $CrexxSource
    $env:PATH = "$env:CREXX_BIN;$env:PATH"
    Invoke-BuildTool cmake ($common + @('-S',$CrexxSource,'-B',$toolchain,'-DCREXX_ENABLE_JIT=ON',
        '-DENABLE_LLAMA=OFF','-DBUILD_TESTING=OFF',"-DLLVM_DIR=$llvm/lib/cmake/llvm","-DPython3_EXECUTABLE=$python"))
    # rxipfc's native link needs the static stream provider in addition to the VM plugin.
    Invoke-BuildTool cmake @('--build',$toolchain,'--parallel',$Jobs,'--target',
        'crexx','rxvm','rxforge','rxas','rxlink','rxc','rxstdlib_forge','rxcpack','cstream_static')
    Invoke-BuildTool cmake ($common + @('-S',$repo,'-B',$native,'-DCRXVIEW_ENGINE=ON','-DCRXVIEW_VIEWER=ON',
        '-DBUILD_TESTING=ON',"-DCREXX_BIN=$env:CREXX_BIN","-DCREXX_SRC=$CrexxSource",
        "-DZLIB_ROOT=$env:ZLIB_ROOT","-DPython3_EXECUTABLE=$python"))
    Invoke-BuildTool cmake @('--build',$native,'--parallel',$Jobs)
    Invoke-BuildTool ctest @('--test-dir',$native,'--output-on-failure')
    Invoke-BuildTool cmake @('--build',$native,'--target','viewer-check')
    Write-Host "Viewer ready at $native\viewer\Release\CrxView.exe"
} finally {
    Pop-Location
}
