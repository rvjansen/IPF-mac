"""Stage a tested viewer, its runtime files and the CLI tools in one ZIP."""

import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import zipfile


ROOT = Path(__file__).resolve().parents[2]
TOOLS = ("rxipfc", "inf2ipf", "md2ipf", "book2md")


def windows_files(base, stage, viewer):
    viewer = viewer or base / "native/viewer/Release"
    shutil.copytree(viewer, stage, ignore=shutil.ignore_patterns("*.pdb"))
    for name in ("CrxView.exe", "CrxView.runtimeconfig.json", "CrxView.pri", "crxview_engine.dll",
                 "coreclr.dll", "hostfxr.dll", "hostpolicy.dll", "System.Private.CoreLib.dll", "Microsoft.UI.Xaml.dll"):
        if not (stage / name).is_file():
            raise FileNotFoundError(viewer / name)
    shutil.copy2(ROOT / "windows/README.md", stage)
    zlib = Path(os.environ.get("ZLIB_SOURCE", base / "zlib-source"))
    shutil.copy2(zlib / "LICENSE", stage / "zlib-LICENSE.txt")
    assets = json.loads((ROOT / "windows/obj/project.assets.json").read_text(encoding="utf-8-sig"))
    config = json.loads((stage / "CrxView.runtimeconfig.json").read_text(encoding="utf-8-sig"))
    frameworks = config["runtimeOptions"].get("includedFrameworks", [])
    version = next((f["version"] for f in frameworks if f["name"] == "Microsoft.NETCore.App"), None)
    if not version:
        raise RuntimeError("The Windows ZIP requires a self-contained .NET build")
    runtime = Path("microsoft.netcore.app.runtime.win-" + base.name, version)
    pack = next(Path(folder, runtime) for folder in assets["packageFolders"] if Path(folder, runtime).is_dir())
    for name in ("LICENSE.TXT", "THIRD-PARTY-NOTICES.TXT"):
        shutil.copy2(pack / name, stage / ("dotnet-" + name))
    sdk = next(lib["path"] for key, lib in assets["libraries"].items()
               if key.lower().startswith("microsoft.windowsappsdk/"))
    package = next(Path(folder, sdk) for folder in assets["packageFolders"] if Path(folder, sdk).is_dir())
    for name in ("license.txt", "NOTICE.txt"):
        shutil.copy2(package / name, stage / ("WindowsAppSDK-" + name))


def macos_files(base, stage, arch):
    app = stage / "crxview.app"
    subprocess.run(["ditto", base / "crxview.app", app], check=True)
    subprocess.run(["codesign", "--verify", "--deep", "--strict", app], check=True)
    for binary in [app / "Contents/MacOS/crxview", *(base / "bin" / tool for tool in TOOLS)]:
        subprocess.run(["lipo", binary, "-verify_arch", arch], check=True)
    shutil.copy2(ROOT / "macos/README.md", stage)


def package(target, viewer=None):
    system, arch = target.split("-")
    windows = system == "windows"
    base = ROOT / ("build/" + arch if windows else "macos/build")
    tools = base / "native/bin" if windows else base / "bin"
    source = Path(os.environ.get("CREXX_SRC", base / "crexx-source"))
    suffix = ".exe" if windows else ""
    output = ROOT / "build/packages"
    output.mkdir(parents=True, exist_ok=True)
    name = "crxview-" + target
    with tempfile.TemporaryDirectory(dir=output) as temp:
        stage = Path(temp, name)
        if windows:
            windows_files(base, stage, viewer)
        else:
            macos_files(base, stage, arch)
        (stage / "bin").mkdir()
        for tool in TOOLS:
            binary = stage / "bin" / (tool + suffix)
            shutil.copy2(tools / (tool + suffix), binary)
            if target == "macos-x86_64":
                # Intel linkers can leave standalone executables unsigned.
                subprocess.run(["codesign", "--force", "--sign", "-", binary], check=True)
        for notice in ("AUTHORS", "COPYING"):
            shutil.copy2(ROOT / "macos" / notice, stage)
        shutil.copy2(source / "LICENSE", stage / "cREXX-LICENSE.txt")
        # Exercise the staged compiler and exporter away from the build directory.
        guide = stage / "README.inf"
        subprocess.run([stage / "bin" / ("rxipfc" + suffix), "--utf8", ROOT / "README.ipf", guide],
                       cwd=stage, check=True)
        text = subprocess.check_output([stage / "bin" / ("book2md" + suffix), guide, "-"], cwd=stage)
        if b"crxview" not in text:
            raise RuntimeError("The packaged tools could not round-trip the guide")

        archive = Path(temp, name + ".zip")
        if windows:
            shutil.make_archive(str(archive.with_suffix("")), "zip", temp, name)
        else:
            subprocess.run(["ditto", "-c", "-k", "--keepParent", stage, archive], check=True)
        with zipfile.ZipFile(archive) as package_zip:
            corrupt = package_zip.testzip()
            if corrupt:
                raise RuntimeError(f"Corrupt entry: {corrupt}")
        print(archive.replace(output / archive.name))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target", choices=("macos-arm64", "macos-x86_64", "windows-arm64", "windows-x64"))
    parser.add_argument("--viewer", type=Path, help="Override the Windows viewer build directory")
    args = parser.parse_args()
    package(args.target, args.viewer)
