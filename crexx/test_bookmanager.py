"""Exercise BookManager topic boundaries without distributing sample books."""
from pathlib import Path
from struct import pack, pack_into
import subprocess
import sys
import tempfile


def field(data):
    assert len(data) < 240
    return bytes([len(data)]) + data


def page(kind, data):
    return (pack(">HH", kind, len(data) + 4) + data).ljust(4096, b"\0")


def book(first, heading):
    # Each dictionary run holds one complete EBCDIC literal. All keys use
    # two bytes, so each text line below consists of just one key.
    words = ["ctitle=Fixture", "cmetadata", heading + "COVER", "ST Book Cover",
             "   Title", "shEND", "ST End", " Last paragraph", "   Edition"]
    runs = b"".join(field(pack(">H", i) + field(word.encode("cp500")))
                    for i, word in enumerate(words))
    dictionary = page(256, field(b"\0\0\0" + runs))

    def record(*keys):
        return field(b"".join(field(b"" if key is None else pack(">H", key)) for key in keys))

    records = record(0) + record(1) * (first - 2) + record(2, 3, 4, None, 8) + record(5, 6, 7)
    header = bytearray(4096)
    header[16:20] = " 1.2".encode("cp500")
    for offset, value in [(22, 3), (40, 2), (44, len(words)), (46, 1),
                          (54, first + 1), (56, 1), (58, 3), (60, 104), (62, 2), (76, 500)]:
        pack_into(">H", header, offset, value)
    pack_into(">4H", header, 104, 2, 0, first, first + 1)
    return pack(">H", 1).ljust(4096, b"\0") + header + dictionary + page(0, records)


with tempfile.TemporaryDirectory() as work:
    path = Path(work) / "fixture.boo"
    command = [Path(sys.argv[1]).resolve() / "book2md", path, "-"]
    for first, heading in [(2, "sh"), (2, "SH"), (7, "sh"), (4, "SH")]:
        path.write_bytes(book(first, heading))
        text = subprocess.check_output(command).decode("utf-8")
        assert "Book Cover" in text and "   Title\n\n   Edition" in text, text
        assert "End" in text and "Last paragraph" in text and "cmetadata" not in text, text

    for invalid in [book(4, "XX"), book(1, "sh")]:
        path.write_bytes(invalid)
        assert subprocess.run(command, capture_output=True).returncode == 1
