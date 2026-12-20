"""Small PDF fixtures with nonsequential page order, outline and link."""
from pathlib import Path
import sys
import zlib


def stream(data, compressed=False):
    if compressed:
        data = zlib.compress(data)
    filters = b"/Filter /FlateDecode " if compressed else b""
    return b"<< " + filters + b"/Length %d >>\nstream\n" % len(data) + data + b"\nendstream"


def write_pdf(path, trailer=b"", kids=b"4 0 R 3 0 R", graphics=None, xref_stream=False, blank=False):
    objects = [
        b"<< /Type /Catalog /Pages 2 0 R /Outlines 8 0 R >>",
        b"<< /Type /Pages /Count 2 /MediaBox [0 0 300 400] /Kids [" + kids +
        b"] /Resources << /Font << /F1 7 0 R >> >> >>",
        b"<< /Type /Page /Parent 2 0 R /Contents [6 0 R] >>",
        b"<< /Type /Page /Parent 2 0 R /Contents 5 0 R /Annots [10 0 R] >>",
        stream(rb"BT /F1 12 Tf 25 300 Td (First \(page\) caf\351) Tj ET", True),
        stream(graphics or b"BT /F1 12 Tf 25 300 Td [(Second ) <70616765>] TJ ET"),
        b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>",
        b"<< /Type /Outlines /First 9 0 R /Last 9 0 R /Count 1 >>",
        b"<< /Title (Next chapter) /Parent 8 0 R /Dest [3 0 R /Fit] >>",
        b"<< /Type /Annot /Subtype /Link /Rect [20 290 160 320] /Dest [3 0 R /Fit] >>",
    ]
    if blank:
        objects[4] = objects[5] = stream(b"10 10 50 50 re f")
    doc = bytearray(b"%PDF-1.7\n" if xref_stream else b"%PDF-1.4\n")
    offsets = []
    for i, body in enumerate(objects, 1):
        offsets.append(len(doc))
        doc += b"%d 0 obj\n" % i + body + b"\nendobj\n"
    xref = len(doc)
    if xref_stream:
        entries = bytearray(b"\0\0\0\0\xff\xff")
        for offset in offsets + [xref]:
            entries += b"\1" + offset.to_bytes(3, "big") + b"\0\0"
        data = zlib.compress(entries)
        doc += b"11 0 obj\n<< /Type /XRef /Size 12 /Root 1 0 R /W [1 3 2] "
        doc += b"/Filter /FlateDecode /Length %d >>\nstream\n" % len(data) + data
        doc += b"\nendstream\nendobj\nstartxref\n%d\n%%%%EOF\n" % xref
        path.write_bytes(doc)
        return
    doc += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objects) + 1)
    for offset in offsets:
        doc += b"%010d 00000 n \n" % offset
    doc += b"trailer\n<< /Size 11 /Root 1 0 R " + trailer + b" >>\nstartxref\n%d\n%%%%EOF\n" % xref
    path.write_bytes(doc)


if __name__ == "__main__":
    folder = Path(sys.argv[1])
    write_pdf(folder / "pages.pdf")
    write_pdf(folder / "no-text.pdf", blank=True)
    write_pdf(folder / "xref.pdf", xref_stream=True,
              graphics=b"BT /F1 12 Tf 25 300 Td (Language Reference) Tj ET")
    write_pdf(folder / "vector.pdf", graphics=(
        b"q 1 0 0 1 40 20 cm 1 0 0 rg 10 10 140 80 re f Q "
        b"0 G 4 w 20 180 m 100 200 200 300 260 360 c 100 320 l s"))
    write_pdf(folder / "cycle.pdf", kids=b"2 0 R")
    write_pdf(folder / "encrypted.pdf", trailer=b"/Encrypt 11 0 R")
