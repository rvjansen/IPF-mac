"""Exercise BookManager topic boundaries without distributing sample books."""
from pathlib import Path
from struct import pack, pack_into
import subprocess
import sys
import tempfile


def field(data):
    if len(data) >= 240:
        return pack(">H", 0xF000 + len(data)) + data
    return bytes([len(data)]) + data


def page(kind, data):
    return (pack(">HH", kind, len(data) + 4) + data).ljust(4096, b"\0")


def book(first, heading, repeat=False, corrupt=False, numbered=False):
    # Each dictionary run holds one complete EBCDIC literal. All keys use
    # two bytes, so each text line below consists of just one key.
    words = ["ctitle=Fixture", "cmetadata", heading + "COVER", "ST Book Cover",
             "   Title", "shEND", "ST End", " Last paragraph", "   Edition",
             "cz FLOW P 3 3", " . This   is    prose.", "cz OFF TABLE", "   Key      Value",
             "chdlevel :H0", "cz OFF GRID", " :" + " " * 37 + "Chapter   one",
             "cz OFF EGRID", "cselect 39 13 COVER",
             "   First sentence.   Second sentence.", "cz OFF LINES",
             "    341I First", "   1018I Second", "cz OFF ELINES 0 0",
             " : Next   line.", "cz OFF XMP", " .   code   example", "cz OFF EXMP"]
    if numbered:
        words.extend(["ctopicn 2", "ctopicn 3"])
    entries = [field(pack(">H", i) + field(word.encode("cp500")))
               for i, word in enumerate(words)]
    runs = b"".join(entries)
    if repeat:
        last = entries[-1]
        runs += last[:-1] + bytes([last[-1] ^ 1]) if corrupt else last
    dictionary = page(256, field(b"\0\0\0" + runs))

    def record(*keys):
        if numbered and keys[0] in (2, 5):
            keys = (keys[0], 27 if keys[0] == 2 else 28, *keys[1:])
        return field(b"".join(field(b"" if key is None else pack(">H", key)) for key in keys))

    records = record(0) + record(1) * (first - 2) + record(2, 3, 4, None, 8)
    records += record(5, 6, 13, 9, 10, 23, None, 11, 12, None, 14, 17, 15, None, 16,
                      18, 19, 20, 21, 22, 7, None, 24, 25, 26)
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
        text = subprocess.check_output(command, encoding="utf-8")
        assert "Book Cover" in text and "   Title\n\n   Edition" in text, text
        assert "This is prose. Next line." in text.split("```")[2], text
        assert "   Key      Value" in text.split("```")[3], text
        assert "Chapter one" in text and " :" not in text, text
        sections = text.split("```")
        assert "First sentence. Second sentence." in sections[4], text
        assert sections[5] == "\n    341I First\n   1018I Second\n", text
        assert "Last paragraph" in sections[6], text
        assert sections[7] == "\n .   code   example\n", text
        assert "End" in text and "Last paragraph" in text and "cmetadata" not in text, text

    # AM0F1002 repeats the final dictionary run with the same starting key.
    path.write_bytes(book(2, "sh"))
    expected = subprocess.check_output(command)
    path.write_bytes(book(2, "sh", repeat=True))
    assert subprocess.check_output(command) == expected

    # DWKR0000 has no leading copyright page and two out-of-range offsets.
    indexed = bytearray(book(4, "sh", numbered=True)[4096:])
    path.write_bytes(indexed)
    intact = subprocess.check_output(command)
    pack_into(">2H", indexed, 108, 8025, 46228)
    path.write_bytes(indexed)
    assert subprocess.check_output(command) == intact
    wrong_number = indexed.replace("ctopicn 3".encode("cp500"), "ctopicn 4".encode("cp500"))
    pack_into(">H", indexed, 108, 3)  # Valid offset, but disagrees with SH.
    for bad in (wrong_number, indexed):
        path.write_bytes(bad)
        assert subprocess.run(command, capture_output=True).returncode == 1

    for invalid in [book(4, "XX"), book(1, "sh"), book(2, "sh", repeat=True, corrupt=True),
                    book(2, "sh", repeat=True)[:-4096]]:
        path.write_bytes(invalid)
        assert subprocess.run(command, capture_output=True).returncode == 1
