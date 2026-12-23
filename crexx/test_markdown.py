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


def compile_project(project):
    ipf = project / "book.ipf"
    inf = project / "book.inf"
    subprocess.run([tools / "rxipfc", "--utf8", ipf, inf], cwd=project, check=True)
    return subprocess.check_output([export, inf, "-"], encoding="utf-8")


with tempfile.TemporaryDirectory() as work:
    root = Path(work)
    converter = tools / "md2ipf"
    sample = Path("macos/test/Markdown.md").resolve()
    project = root / "example project"
    subprocess.run([converter, sample, project], check=True)
    ipf = project / "book.ipf"
    text = ipf.read_text(encoding="utf-8")
    assert ":h1 id=T1.A reader’s notebook" in text
    assert ":hp2.bold text:ehp2." in text and ":hp1.emphasis:ehp1." in text
    assert ":link reftype=hd refid=T3.the example:elink." in text
    assert ":link reftype=hd refid=T1.Back to the top:elink." in text
    assert ":link reftype=hd refid=T4.Jump to the second Data heading:elink." in text
    assert ":ul." in text and ":li.[x]" in text and ":ol." in text
    assert ":table cols=" in text and ":c.left | right" in text
    assert ":artwork name='image-1.bmp'." in text
    assert (project / "image-1.bmp").read_bytes() == (sample.parent / "pos/ide1c.bmp").read_bytes()
    assert "rxipfc --utf8 book.ipf book.inf" in (project / "README.txt").read_text()
    body = compile_project(project)
    assert "Café" in body and "## Code and links" in body and "# Not a heading" in body
    recovered = root / "roundtrip"
    subprocess.run([tools / "inf2ipf", project / "book.inf", recovered], check=True)
    links = (recovered / "book.ipf").read_text(encoding="utf-8")
    assert "refid=T3.the example:elink." in links and "refid=T1.Back to the top:elink." in links
    assert "refid=T4.Jump to the second Data heading:elink." in links
    assert len(list(recovered.glob("*.bmp"))) == 1
    assert subprocess.run([converter, sample, project], capture_output=True).returncode
    assert ipf.read_text(encoding="utf-8") == text
    assert not list(root.glob("*.ipf-*"))
    assert subprocess.run([converter, project / "book.inf"], capture_output=True).returncode

    for name, content in [("empty", ""), ("title", "# Only a heading"),
                          ("long", "# Long token\n" + "a" * 510)]:
        path = root / (name + ".md")
        path.write_text(content, encoding="utf-8")
        subprocess.run([converter, path], check=True)
        compile_project(path.with_suffix(".recovered"))

    nested = root / "docs"
    nested.mkdir()
    source = nested / "special.markdown"
    source.write_text("# " + "é" * 36 + """

:p.A & B\x20\x20
.im absent.ipf

```
:exmp.
:euserdoc.
.im absent.ipf
```

![Outside](../example project/image-1.bmp)
![Web](https://example.org/a.bmp)
![Missing](missing.bmp)
""", encoding="utf-8")
    subprocess.run([converter, source], check=True)
    project = nested / "special.recovered"
    raw = (project / "book.ipf").read_text(encoding="utf-8")
    assert raw.count(":euserdoc.") == 1 and "&colon.p.A &amp. B" in raw
    assert not list(project.glob("*.bmp"))
    assert "[Image&colon. Outside]" in raw and "[Image&colon. Web]" in raw
    assert "absent.ipf" in compile_project(project)
print("Verified Markdown to IPF projects, links, artwork, escaping and recompilation.")
