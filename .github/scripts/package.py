"""Stage a tested viewer, its runtime files and the three CLI tools in one ZIP."""

import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import zipfile


ROOT = Path(__file__).resolve().parents[2]
TOOLS = ("rxipfc", "inf2ipf", "book2md")


def windows_files(base, stage):
    viewer = base / "native/viewer/Release"
    shutil.copytree(viewer, stage, ignore=shutil.ignore_patterns("*.pdb"))
    for name in ("CrxView.exe", "CrxView.runtimeconfig.json", "CrxView.pri", "crxview_engine.dll"):
        if not (stage / name).is_file():
            raise FileNotFoundError(viewer / name)
    shutil.copy2(ROOT / "windows/README.md", stage)
    zlib = Path(os.environ.get("ZLIB_SOURCE", base / "zlib-source"))
    shutil.copy2(zlib / "LICENSE", stage / "zlib-LICENSE.txt")
    assets = json.loads((ROOT / "windows/obj/project.assets.json").read_text(encoding="utf-8-sig"))
    sdk = next(lib["path"] for key, lib in assets["libraries"].items()
               if key.lower().startswith("microsoft.windowsappsdk/"))
    package = next(Path(folder, sdk) for folder in assets["packageFolders"] if Path(folder, sdk).is_dir())
    for name in ("license.txt", "NOTICE.txt"):
        shutil.copy2(package / name, stage / ("WindowsAppSDK-" + name))


def macos_files(base, stage):
    app = stage / "crxview.app"
    subprocess.run(["ditto", base / "crxview.app", app], check=True)
    subprocess.run(["codesign", "--verify", "--deep", "--strict", app], check=True)
    for binary in [app / "Contents/MacOS/crxview", *(base / "bin" / tool for tool in TOOLS)]:
        subprocess.run(["lipo", binary, "-verify_arch", "arm64"], check=True)
    shutil.copy2(ROOT / "macos/README.md", stage)


def package(target):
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
            windows_files(base, stage)
        else:
            macos_files(base, stage)
        (stage / "bin").mkdir()
        for tool in TOOLS:
            shutil.copy2(tools / (tool + suffix), stage / "bin")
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
    parser.add_argument("target", choices=("macos-arm64", "windows-arm64", "windows-x64"))
    package(parser.parse_args().target)
