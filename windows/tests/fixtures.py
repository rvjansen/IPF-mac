"""Generate small documents for the Windows reader integration checks."""
from pathlib import Path
import struct
import subprocess
import sys

root = Path(__file__).resolve().parents[2]
out = root / "windows" / "obj"
out.mkdir(exist_ok=True)
for name in ("djvu_fixture", "pdf_fixture"):
    subprocess.run([sys.executable, root / "crexx" / (name + ".py"), out], check=True)

# BookManager 1.2 with one dictionary page and two records.
book = bytearray(16384)
def word(offset, value):
    struct.pack_into(">H", book, offset, value)

tokens = ["ctitle=Sample", "shintro", "ST1 Introduction", " Hello reader"]
word(0, 1)
for key, value in {16:16625, 18:19442, 22:3, 40:2, 44:len(tokens), 46:1,
                   54:2, 56:1, 58:3, 60:100, 62:1, 76:500, 100:1, 104:2}.items():
    word(4096 + key, value)

def record(data):
    return bytes([len(data)]) + data

def page(offset, tag, body):
    word(offset, tag)
    word(offset + 2, len(body) + 4)
    book[offset+4:offset+4+len(body)] = body

runs = b"".join(record(struct.pack(">H", i) + record(t.encode("cp500"))) for i,t in enumerate(tokens))
page(8192, 256, record(bytes(3) + runs))
lines = [record(struct.pack(">H", i)) for i in range(len(tokens))]
page(12288, 0, record(lines[0]) + record(b"".join(lines[1:])))
(out / "sample.boo").write_bytes(book)
