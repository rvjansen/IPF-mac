# crxview and rxipfc for macOS

See the [build requirements](../README.md) and [compiler guide](../crexx/compiler/README.md).
From this directory, run `make` to build the viewer, rxipfc, inf2ipf, md2ipf and book2md.
Use `make tools` for just the command-line tools, `make viewer` for the app,
or `make check` for the regression suite.
`make install` installs the command-line tools under PREFIX (default /usr/local).
`make package` produces a tar archive of the tools.

## Publications and windows

Open one or more files with Command-O, the folder button, or Finder.
The first publication replaces the welcome guide. Further publications
open as tabs in the same running app. Use the **Window** menu to select
a publication by title. Each tab keeps its own reading position and search.

Choose **Window → Detach Tab** (Shift-Command-D) or drag a tab out of the
tab bar to compare publications side by side. **Window → Open Copy in
Separate Instance** reopens the current file in a second crxview process
with an independent reading position. Command-W closes the current tab.
Closing the last window quits that instance of crxview.

## Sidebar

Choose **Contents** to browse the chapter tree or **Thumbnails** to jump
to a page by its preview. PDFs and DjVu files without bookmarks open directly
in Thumbnails. Search temporarily replaces either view with matching pages.
Clear the search to return to the same sidebar view.

## Markdown

Open a `.md` or `.markdown` document with Command-O or **Open With** in Finder.
Use **Contents** to jump between headings. **Continuous Markdown** in the gear
menu switches between scrolling the whole document and reading one section
at a time. See [Markdown support](../README.md#read-markdown-on-macos).

## DjVu

Open a `.djvu` or `.djv` file to read its JB2 foreground. Use the text
viewfinder button for embedded OCR text. See the [DjVu notes](../README.md#read-djvu-scans)
for supported layers and limitations.

## Reading settings

Click the gear to select the page appearance, enable **Two Pages** separately
for PDF, DjVu and BookManager, or switch off page-turning swipes.
Only mouse and trackpad swipes animate the page change. Keyboard and toolbar
navigation is instant. Reduce Motion also disables the slide for swipes.
Two-page mode stays active as you resize the window. BookManager
shows independently scrollable topics. INF and HLP keep a single topic.

Click halfway up the left or right edge of the reading area to go back or
forward one page or pair. Arrows appear on hover. You can also swipe
horizontally or vertically. If the page extends beyond the window in the
direction of the swipe, the gesture scrolls within the page.
Selecting an outline item, search result or link jumps directly to it.

**Open DjVu on Page 2** applies when opening the next multi-page scan. In
two-page mode the cover stands alone and the first pair is pages 2 and 3.

## Keyboard navigation

Use ↓, → or Page Down for the next page or topic. Use ↑, ← or Page Up
for the previous one. These keys keep their editing functions in Search.
On a compact Mac keyboard, Fn-↓ and Fn-↑ send Page Down and Page Up.

## Credits

**IBM** introduced the Information Presentation Facility (IPF) with OS/2
1.2. Its compiler produced online books (`.inf`) and help files (`.hlp`).
See IBM's [OS/2 2.0 Information Presentation Facility Guide and Reference][ipf-guide]
(March 1992, S10G-6262-00).

[ipf-guide]: https://www.bitsavers.org/pdf/ibm/pc/os2/OS2_2.x/IBM_OS2_2.0_Technical_Library_1992/S10G-6262-00_OS2_2.0_Information_Presentation_Facility_Guide_and_Reference_199203.pdf#page=16

**L.W. Haynes** wrote the original Open Watcom WIPFC compiler, as recorded
in [AUTHORS](AUTHORS).

**OpenAI Codex** developed the macOS port, the `crxview.app` reader
and the `inf2ipf` decompiler in collaboration with the project maintainer.

See [IBM OS/2 manuals](doc/README.md) for the IPF tag reference, compiler
options and Help Manager documentation.

## Export Markdown

Choose **Export → Export Markdown…** (Shift-Command-M) to save the whole
book as UTF-8 text with headings and tables. Run `book2md manual.inf` for
the same export from Terminal. See the [Markdown export guide](../README.md#export-text-and-tables-as-markdown)
for BookManager and searchable PDFs.

## Export Markdown, INF or HLP as IPF

In crxview, open a book and press Shift-Command-E or choose Export → Export IPF….
Choose a parent folder. Finder will reveal the resulting book.ipf inside
a new project directory. Keep this directory outside build/ when editing
because make clean removes the build tree.

For Markdown use `md2ipf notes.md` and compile with `rxipfc --utf8`.
See [Convert Markdown to IPF](../README.md#convert-markdown-to-ipf).

The command-line exporter is part of the rxipfc package. With its bin/
directory on your PATH, run the following for a CP850 book.

```sh
inf2ipf manual.inf
cd manual.recovered
rxipfc -i -l en_US book.ipf book.inf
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

## License

See COPYING and AUTHORS. Any use, including reproduction, modification or
distribution, constitutes acceptance of the Sybase Open Watcom Public
License 1.0. If you do not accept all its terms, do not use the code.

## crxview for macOS

Run `make viewer-check` with Xcode's Swift compiler to build the SwiftUI
viewer and check its decoder. The app targets macOS 13 or later on the build
machine's architecture. Launch it from Finder or run
`open "build/crxview.app"` in Terminal. The standalone, ad hoc signed
archive is `build/crxview.zip`.

The app opens the compiled [crxview guide](../README.ipf) on startup.
The build uses rxipfc, which has its own English profiles. For the legacy
Open Watcom ipfc, point `WIPFC` at the included language and entity files.

```sh
export WIPFC="$PWD/build/crxview.app/Contents/Resources/share/ipfc"
```

Click + or − beside a chapter
to expand or collapse its subtopics. Expand all and Collapse all apply
to the whole book. Search includes headings and text inside folded chapters.
Clearing the filter reveals the selected topic. Press Command-O to select an INF, HLP, BookManager or supported PDF file. Use Command-[ and Command-] to
move between topics. Tables, examples and diagrams marked as monospaced
use a fixed-width font automatically and scroll horizontally. The toolbar
font toggle extends fixed-width text to the whole topic.

Press Command-F to search across the book. Search results include a short
excerpt, and the reader highlights matches. Press Return to select the
first result. Click an underlined cross-reference or footnote to follow it.
Use the curved back arrow or Command-Left to return.

For [experimental PDF support](../README.md#try-the-experimental-pdf-reader),
choose a page in the sidebar and use the size buttons to zoom. A bookmark
label appears beside the page number when available. Export IPF and
Monospaced Text are disabled for PDFs.

The viewer displays raw and LZW-compressed OS/2 core bitmaps at 1, 4, 8
and 24 bits per pixel. Wide images scroll horizontally by default. To fit a screenshot
to the reading width, save it as an uncompressed 24-bit BMP and use
`:artwork name='screenshot.bmp' fit.` in your IPF source. Click the fitted
image to see it at full size, then click again to fit it. Export IPF
preserves the flag and the original bitmap pixels.

Image-map hotspots,
external book links, executable actions and Windows installer INF files
are unsupported.
