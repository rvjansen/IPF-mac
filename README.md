# ipfc and infviewer for macOS

Native command-line port of the Open Watcom OS/2 IPF compiler. The baseline
comes from the ow_daily tree marked change 39044, including banner headers
from bld/watcom/h. Git history records the original import and macOS changes.

## Credits

**IBM** introduced the Information Presentation Facility (IPF) with OS/2
1.2. Its compiler produced online books (`.inf`) and help files (`.hlp`).
See IBM's [OS/2 2.0 Information Presentation Facility Guide and Reference][ipf-guide]
(March 1992, S10G-6262-00).

[ipf-guide]: https://www.bitsavers.org/pdf/ibm/pc/os2/OS2_2.x/IBM_OS2_2.0_Technical_Library_1992/S10G-6262-00_OS2_2.0_Information_Presentation_Facility_Guide_and_Reference_199203.pdf#page=16

**L.W. Haynes** wrote the original Open Watcom WIPFC compiler, as recorded
in [AUTHORS](AUTHORS). The macOS version is distributed here as `ipfc`.

**OpenAI Codex** developed the macOS port, the `infviewer.app` reader
and the `inf2ipf` decompiler in collaboration with the project maintainer.

See [IBM OS/2 manuals](doc/README.md) for the IPF tag reference, compiler
options and Help Manager documentation.

## Build and use

Install Apple's Command Line Tools, then run these commands from the repository.

```sh
make -j8
build/bin/ipfc -i test/pos/pos1.ipf build/example.inf
make check
make package
```

Extract the archive in build/ and keep bin/ and share/ together. The executable
finds its resources relative to its own location. Set WIPFC to override the
resource directory. For a user-local installation run
`make install PREFIX="$HOME/.local"`.

```sh
ipfc -i manual.ipf             # creates manual.inf
ipfc -i manual.ipf book.inf    # explicit output
ipfc manual.ipf                # creates manual.hlp
ipfc -i -l de_DE manual.ipf    # German resources
```

Run from the document directory or set IPFCIMBED and IPFCARTWORK to
colon-separated directories for includes and images.

## Recover an OS/2 INF book as IPF

In infviewer, open a book and press Shift-Command-E or click Export IPF.
Choose a parent folder. Finder will reveal the resulting book.ipf inside
a new project directory. Keep this directory outside build/ when editing
because make clean removes the build tree.

The command-line exporter is part of the ipfc package. With its bin/
directory on your PATH, run the following for a CP850 book.

```sh
inf2ipf manual.inf
cd manual.recovered
ipfc -i -l en_US book.ipf
```

An optional second argument specifies a new output directory. Existing
directories are never replaced. Each project contains UTF-8 book.ipf,
a README.txt with the suggested compiler command, and any recovered
bitmap files. Use the profile in that README for the original code page.
The port supplies en_US437 for older US books. Unrecognized output
profiles fall back to enUSUTF8, which older readers may not support.

This reconstructs headings, hidden topics, resource IDs, paragraphs,
internal links, automatic panel references, footnotes, basic index entries
and artwork. Tables and literal examples become fixed-width :xmp. blocks.
Expect differences in whitespace and styling. Macro definitions, comments,
original filenames, includes and original table markup are lost in compilation.
External actions, image-map hotspots, index sort keys and synonym lists are
omitted. Unsupported images get a placeholder and a note in README.txt.

Run make check to exercise ten decompile/recompile comparisons. The build/compare
test executable also accepts an original and a rebuilt INF file.

## Text and compatibility

Each input file is decoded in memory as UTF-8 (optional BOM), falling back
to the selected locale's code page. Set WIPFC_LEGACY=1 to force legacy input
if the bytes are ambiguous. Output uses the locale's code page. Examples
include en_US (850), fr_FR (437), and ja_JA (932). Unrepresentable characters
can cause a conversion error. The experimental enUSUTF8 profile uses code
page zero. Check reader support before using that profile.

The macOS port uses Apple Clang, system iconv, and an anonymous temporary
file for bitmap data. The Japanese profile omits the unused RemoveNL range
whose final byte pair is invalid CP932.

The checks exercise the ten original positive documents, including pos8a
via pos8, and the ten diagnostic cases. They use file and Open Watcom's
ipfcdump to inspect the generated files and extract bitmaps. Additional
tests compare UTF-8 and OEM inputs. These are structural checks. Rendering
in an OS/2 viewer and Intel Mac execution remain unverified.

## License

See COPYING and AUTHORS. Any use, including reproduction, modification or
distribution, constitutes acceptance of the Sybase Open Watcom Public
License 1.0. If you do not accept all its terms, do not use the code.

## infviewer for macOS

Run `make viewer-check` with Xcode's Swift compiler to build the SwiftUI
viewer and check its decoder. The app targets macOS 13 or later on the build
machine's architecture. Launch it from Finder or run
`open "build/infviewer.app"` in Terminal. The standalone, ad hoc signed
archive is `build/infviewer.zip`.

The app opens a four-topic sample book. Click + or − beside a chapter
to expand or collapse its subtopics. Expand all and Collapse all apply
to the whole book. Search includes headings and text inside folded chapters.
Clearing the filter reveals the selected topic. Press Command-O to select an OS/2
INF file. Use Command-[ and Command-] to
move between topics. Tables, examples and diagrams marked as monospaced
use a fixed-width font automatically and scroll horizontally. The toolbar
font toggle extends fixed-width text to the whole topic.

Press Command-F to search across the book. Search results include a short
excerpt, and the reader highlights matches. Press Return to select the
first result. Click an underlined cross-reference or footnote to follow it.
Use the curved back arrow or Command-Left to return.

The viewer displays raw and LZW-compressed OS/2 core bitmaps at 1, 4, 8
and 24 bits per pixel. Wide images scroll horizontally. Image-map hotspots,
external book links, executable actions and Windows installer INF files
are unsupported.
