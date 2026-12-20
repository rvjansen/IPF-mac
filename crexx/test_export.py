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
    damaged = bytearray(source.read_bytes())
    damaged[int.from_bytes(damaged[78:82], "little")] = 0
    bad = Path(work) / "bad.inf"
    bad.write_bytes(damaged)
    subprocess.run([tools / "inf2ipf", bad], check=True)
    report = (bad.with_suffix(".recovered") / "README.txt").read_text(encoding="utf-8")
    assert "Unsupported image at offset 0" in report
    assert not list(Path(work).glob("*.ipf-*"))
print("Verified five bitmap files, export, rebuild, overwrite protection and missing artwork.")
