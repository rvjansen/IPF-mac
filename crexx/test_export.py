"""Exercise both native tools without relying on the macOS test harness."""
from pathlib import Path
import subprocess
import sys
import tempfile
import zlib

tools = Path(sys.argv[1]).resolve()
source = Path("crexx/compiler/test/reference/pos3.inf")
# File size and CRC of the original viewer's five decoded OS/2 images.
expected = {118010: 0x778CC1C8, 362: 0x75325D78, 31734: 0x8C6A6677,
            32394: 0x1C82C6D6, 93090: 0xEB2ADDC7}
with tempfile.TemporaryDirectory() as work:
    folder = Path(work) / "recovered book"
    command = [tools / "inf2ipf", source, folder]
    subprocess.run(command, check=True)
    images = list(folder.glob("*.bmp"))
    assert len(images) == 5
    assert {f.stat().st_size: zlib.crc32(f.read_bytes()) for f in images} == expected
    original = (folder / "book.ipf").read_bytes()
    assert subprocess.run(command, capture_output=True).returncode != 0
    assert original == (folder / "book.ipf").read_bytes()
    subprocess.run([tools / "rxipfc", "book.ipf", "rebuilt.inf"], cwd=folder, check=True)
    # FIT belongs to the individual placement, including image maps.
    screenshot = Path("macos/viewer/Reader.bmp").read_bytes()
    (folder / "test.bmp").write_bytes(screenshot)
    (folder / "fit.ipf").write_text(""":userdoc.
:title.Artwork
:h1.Fit
:p.Placements
:artwork name='test.bmp'.
:artwork name='test.bmp' align=center fit.
:artwork name='test.bmp' fit.
:artlink.
:eartlink.
:euserdoc.
""")
    subprocess.run([tools / "rxipfc", folder / "fit.ipf", folder / "fit.inf"], check=True)
    data = (folder / "fit.inf").read_bytes()
    for prefix in ("ff070e00", "ff070e0c", "ff080f0008"):
        assert bytes.fromhex(prefix + "00000000") in data
    subprocess.run([tools / "inf2ipf", folder / "fit.inf", folder / "fit"], check=True)
    placements = [line for line in (folder / "fit/book.ipf").read_text().splitlines()
                  if line.startswith(":artwork ")]
    assert placements == [":artwork name='image-0.bmp'."] + [":artwork name='image-0.bmp' fit."] * 2
    # Compare the Windows BMP input with the decoded OS/2 core BMP.
    decoded = (folder / "fit/image-0.bmp").read_bytes()
    assert int.from_bytes(decoded[18:20], "little") == int.from_bytes(screenshot[18:22], "little")
    assert int.from_bytes(decoded[20:22], "little") == int.from_bytes(screenshot[22:26], "little")
    assert decoded[24:26] == screenshot[28:30] == bytes([24, 0])
    assert decoded[26:] == screenshot[54:]

    damaged = bytearray(source.read_bytes())
    damaged[int.from_bytes(damaged[78:82], "little")] = 0
    bad = Path(work) / "bad.inf"
    bad.write_bytes(damaged)
    subprocess.run([tools / "inf2ipf", bad], check=True)
    report = (bad.with_suffix(".recovered") / "README.txt").read_text(encoding="utf-8")
    assert "Unsupported image at offset 0" in report
    assert not list(Path(work).glob("*.ipf-*"))
print("Verified five legacy bitmaps, fitted screenshot pixels, export, rebuild, overwrite protection and missing artwork.")
