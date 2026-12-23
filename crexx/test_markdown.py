"""Exercise the CLI against compiled IPF and an existing PDF text layer."""
from pathlib import Path
import subprocess
import sys
import tempfile

tools = Path(sys.argv[1]).resolve()
export = tools / "book2md"
with tempfile.TemporaryDirectory() as work:
    root = Path(work)
    source = root / "table.ipf"
    source.write_text(""":userdoc.
:title.Test
:h1 res=1.Test
:p.Café
:h2 res=2.Data
:xmp.
┌──────┬──────┐
│ Name │ Info │
├──────┼──────┤
│ X    │ two  │
│      │ rows │
└──────┴──────┘
:exmp.
:p.Example
:xmp.
  a = b
:exmp.
:euserdoc.
""", encoding="utf-8")
    book = source.with_suffix(".inf")
    subprocess.run([tools / "rxipfc", source, book], check=True)
    subprocess.run([export, book], check=True)
    output = book.with_suffix(".md")
    data = output.read_text(encoding="utf-8")
    assert "# Test" in data and "Café" in data and "## Data" in data, data
    assert "| Name | Info |\n| --- | --- |\n| X | two rows |" in data, data
    assert "```\n  a = b\n```" in data, data
    assert subprocess.run([export, book], capture_output=True).returncode
    assert output.read_text(encoding="utf-8") == data
    # The reader must also open our own exports and preserve the source.
    copy = root / "copy.md"
    subprocess.run([export, output, copy], check=True)
    assert copy.read_bytes() == output.read_bytes()
    for name, raw in [("plain.markdown", b"no headings"),
                      ("empty.md", b""),
                      ("bom.MD", b"\xef\xbb\xbf# Title\r\n\r\n~~~\r\n# literal\r\n~~~")]:
        document = root / name
        document.write_bytes(raw)
        dest = root / (name + ".copy")
        subprocess.run([export, document, dest], check=True)
        assert dest.read_bytes() == raw
        assert subprocess.run([tools / "inf2ipf", document], capture_output=True).returncode
    pdf = tools.parent / "pages.pdf"
    content = subprocess.check_output([export, pdf, "-"], encoding="utf-8")
    assert "# Page 1\n\nFirst (page) café" in content and "# Page 2\n\nSecond page" in content
    empty = root / "no-text.md"
    assert subprocess.run([export, tools.parent / "no-text.pdf", empty], capture_output=True).returncode
    assert not empty.exists()
    image_book = Path("crexx/compiler/test/reference/pos3.inf")
    dest = root / "images omitted.md"
    subprocess.run([export, image_book, dest], check=True)
    body = dest.read_text(encoding="utf-8")
    assert body.strip() and "![" not in body and "<img" not in body
print("Verified Markdown headings, tables, code, Unicode, PDF text, omitted images and overwrite protection.")
