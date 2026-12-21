"""Small original DjVu test vectors. No external DjVu tools needed."""
from pathlib import Path
import struct
import sys


def chunk(tag, data):
    return tag + struct.pack(">I", len(data)) + data + bytes(len(data) % 2)


def page(text, rotation, color=True):
    info = struct.pack(">HHBBHBB", 8, 8, 26, 0, 0x2c01, 22, rotation)
    # JB2 start(8,8), non-symbol H at (2,7) with rows 101/111/101, end.
    # The monochrome variant also places a single pixel at bottom right.
    mask = bytes.fromhex("8ee6746b0b18897f" if color else "8ee6746b0b1deb7f7e47")
    # FGbz, one red BGR entry, one placement, BZZ index zero.
    palette = bytes.fromhex("8000010000ff000001 fffffc849dbfffffffff")
    return chunk(b"FORM", b"DJVU" + chunk(b"INFO", info) + chunk(b"Sjbz", mask)
                 + (chunk(b"FGbz", palette) if color else b"") + text)


folder = Path(sys.argv[1])
# TXTz contains a three-byte length and the UTF-8 bytes for Hello.
first = page(chunk(b"TXTz", bytes.fromhex("fffff6ff21a23d3041cc3b0dffffffff")), 1)
second = page(chunk(b"TXTa", b"\0\0\5Caf\xc3\xa9"), 5)
(folder / "single.djv").write_bytes(b"AT&T" + page(chunk(b"TXTa", b"\0\0\5Hello"), 1, False))
# BZZ directory with unspecified sizes, two page flags, IDs a and b.
directory = bytes.fromhex("fffff2bf9d1fbd33ec7b9dbfffffff")
# A nested outline with destinations #1 and #2.
outline = chunk(b"NAVM", bytes.fromhex("ffffe4fe6fdab7c0e3424bb7f0cbc4b8603aca471b86cfffffffff"))
offset = 16 + 8 + 11 + len(directory) + len(outline)
index = chunk(b"DIRM", struct.pack(">BHII", 129, 2, offset, offset + len(first)) + directory)
doc = b"AT&T" + chunk(b"FORM", b"DJVM" + index + outline + first + second)
(folder / "bundle.djvu").write_bytes(doc)
(folder / "truncated.djvu").write_bytes(doc[:-20])
