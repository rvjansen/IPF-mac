# crxview

The [macOS viewer](macos/README.md) uses cREXX readers for OS/2 INF, HLP
and IBM BookManager books, Markdown, PDF and DjVu. PDF support is experimental. Run the following
commands from the repository root.

On macOS, run `make` to build the viewer and all four command-line tools.
Launch the app with `open macos/build/crxview.app`. Without a document,
crxview opens the [built-in guide](README.ipf). Edit this IPF source and
run `make viewer` to rebuild the bundled `README.inf`.

## Download a build

Open **Actions → Build and package**, select a run and download the ZIP for
your machine from **Artifacts**. Extract the entire folder before launching.

| Artifact | Launch |
| --- | --- |
| `crxview-macos-arm64.zip` | `crxview.app` on Apple silicon |
| `crxview-macos-x86_64.zip` | `crxview.app` on Intel Macs |
| `crxview-windows-arm64.zip` | `CrxView.exe` on Windows ARM64 |
| `crxview-windows-x64.zip` | `CrxView.exe` on Windows x64 |

The Windows ZIPs include .NET and the Windows App SDK. See the
[portable installation instructions](windows/README.md#install-the-portable-version)
for choosing a build and handling Windows download warnings.

The regular macOS packages use ad hoc signing. When release signing is enabled,
version tags also build `crxview-macos-arm64-signed.zip` and
`crxview-macos-x86_64-signed.zip` independently. Prefer the Developer ID signed
and notarized package for your Mac when available. See [release signing](.github/MACOS-SIGNING.md). Each ZIP includes the guide (`README.inf`) and
`rxipfc`, `inf2ipf`, `md2ipf` and `book2md` in the `bin` folder.

The [workflow](.github/workflows/build.yml) runs on pull requests, pushes
to `main`, tags beginning with `v` and manual runs. All four builds use the
[same cREXX revision](crexx/revision.txt). Each job tests its build and
compiles and exports the guide with the packaged tools before uploading.
Version tags produce workflow artifacts without publishing a GitHub Release.

## Build with CMake

The [Windows viewer](windows/README.md) runs on ARM64 and x64. From a fresh
checkout on either architecture, install the prerequisites in the Windows
guide and run this command from PowerShell in the repository root.

```powershell
.\windows\bootstrap.ps1
```

It selects the host architecture, downloads a verified LLVM SDK, builds
static zlib and cREXX, and builds and tests the viewer and command-line
tools. On Windows 11 ARM64, run `.\windows\bootstrap.ps1 -Arch x64` to
produce a separate x64 build. The generated x64 tools run under emulation.

Each target has its own `build/<arch>/native` directory. After bootstrap,
use the same commands on either machine for incremental builds.

```powershell
.\crexx-env.ps1
$out = "build/$env:VSCMD_ARG_TGT_ARCH/native"
cmake --build $out
ctest --test-dir $out --output-on-failure
cmake --build $out --target run-viewer
```

Use `.\crexx-env.ps1 -Arch x64` to select the x64 build on ARM64.
The `viewer` target builds the engine DLL and WinUI app in
`viewer/Release` under the build directory. The `viewer-check` target
exercises additional document formats. Use `--target rxipfc` to build
just the IPF compiler.

The native `engine` target builds the C bridge, forged reader
packages, `inf2ipf`, `md2ipf`, `book2md` and `rxipfc`. It needs zlib development files
and a matching cREXX build with the LLVM backend and forged standard library.
On Windows the engine and viewer default off when that archive is absent. On macOS
and Linux it defaults on. To enable it explicitly, configure with
`-DCRXVIEW_ENGINE=ON -DCREXX_BIN=/path/to/crexx/build/bin`. CMake reads
`CREXX_SRC` from the adjacent cREXX CMake cache unless overridden.
Use `-DCRXVIEW_VIEWER=OFF` for a tools-only build. Native engine tests
require Python 3 and can be disabled with `-DBUILD_TESTING=OFF`.
The macOS SwiftUI app still builds with Make.

## Compile a book in pure crexx

[rxipfc](crexx/compiler/rxipfc.crexx) is a native compiler for IPF sources that writes OS/2 INF and HLP books.
With `rxc`, `rxas` and `rxforge` on PATH, run

```sh
make rxipfc
macos/build/bin/rxipfc crexx/compiler/test/hello.ipf macos/build/hello.inf
```

The compiler builds independently of the viewer.
See the [compiler notes](crexx/compiler/README.md) for the supported
IPF subset, format limits and comparison tests.

## Build the engine without Swift

The shared engine provides the readers, layout, search, bitmap decoding
and IPF and Markdown export. Build it with a C compiler, Make and a matching cREXX
CMake build and zlib development files. Put its `bin` on PATH. The bridge looks for internal VM
headers using the adjacent CMake cache. Override `CREXX_SRC` and
`CREXX_BIN` if needed. Keep `rxc`, `rxas`, `rxforge`, headers and runtime
archives from the same build. Use a fresh build directory after switching
cREXX versions.

```sh
make engine BUILD=build
make engine-check BUILD=build
```

This produces `build/libinf.a`, `build/bin/book2md`, `build/bin/inf2ipf`, `build/bin/md2ipf` and `build/bin/rxipfc`.
Omit `BUILD` to use the viewer's default directory, `macos/build`.
The engine checks exercise Unicode
search, automatic links, footnotes, compressed artwork, export and
recompilation. The build has been tested on macOS. The Linux and Windows
build rules still need validation on their respective platforms. The
Windows rules assume a GNU-compatible toolchain with a POSIX shell.

## Build the viewer on macOS

Use Xcode and the same cREXX build as the engine.

```sh
make crexx-check
open macos/build/crxview.app
```

Use `make viewer` for the standalone app and `make viewer-check` for the
reader tests. The aliases `make crexx-viewer` and `make crexx-check` are
also available. The app links the reader and runtime statically and uses
rxipfc to compile the guide. Run `make check` for compiler comparisons,
reader tests, bitmap extraction and export round trips.

## Read Markdown on macOS

Open a UTF-8 `.md` or `.markdown` file with Command-O. Try this README
or a book exported by crxview. Click a heading in **Contents** to jump to
it. Switch off **Continuous Markdown** in Reading Settings to turn one
section at a time. Command-F searches the displayed text across sections.

Save the file in another editor to refresh the open macOS preview automatically.
The viewer keeps the current heading when possible and updates search results.
If the file is temporarily missing or empty, the last preview stays visible.

The [cREXX reader](crexx/markdown_reader.crexx) groups headings, paragraphs,
lists, quotes, code fences and tables. The macOS viewer uses Foundation
for inline formatting and links. It supports common GitHub Flavored Markdown
features including task lists, strikethrough, automatic links and column
alignment. Checkboxes are read-only. Code blocks have a Copy button and
basic highlighting when the fence names a language.

Click a local image to enlarge it. The viewer loads relative images within
the document folder and its subfolders, and leaves remote images as labels.
Raw HTML is never executed. Complex nested blocks and GitHub-specific
widgets may display as text. Export Markdown saves the original source.

## Export text and tables as Markdown

In crxview, choose **Export → Export Markdown…** or press Shift-Command-M.
The standalone tool uses the same [cREXX formatter](crexx/markdown.crexx).

```sh
make book2md
macos/build/bin/book2md manual.inf
macos/build/bin/book2md reference.boo reference.md
macos/build/bin/book2md scans.djvu scans.md
macos/build/bin/book2md searchable.pdf -
```

With no output argument, the tool creates a sibling file with the extension
`.md`. It refuses to overwrite an existing file. Pass `-` for standard output.

INF and BookManager headings retain their depth up to six levels. Regular
boxed, pipe-delimited and tab-separated tables become Markdown tables with
the first row as the header. Fixed-width examples and irregular grids
remain in fenced blocks. The exporter omits embedded artwork and keeps link
text. It writes UTF-8 and limits input fields and output to 64 MiB each.

PDF and DjVu export uses existing text or OCR layers, with page numbers as headings.
It skips pages without text and fails if the entire PDF has no extractable
text. It does not perform OCR. Reading order and table boundaries depend on
the text layer. On macOS, the viewer and CLI can also use the built-in
PDFKit reader for PDFs the portable reader cannot open.

## Convert Markdown to IPF

On macOS, open a Markdown file and choose **Export → Export IPF…**
(Shift-Command-E). Choose the parent folder for a new editable project.
The portable command uses the same [cREXX converter](crexx/md2ipf.crexx).

```sh
make md2ipf rxipfc
macos/build/bin/md2ipf macos/test/Markdown.md notebook
macos/build/bin/rxipfc --utf8 notebook/book.ipf notebook/book.inf
```

With no destination argument, `md2ipf notes.md` creates `notes.recovered`
beside the source. It never replaces an existing directory. Each project
contains `book.ipf`, a `README.txt` with the build command and any local
BMP artwork. Run the compiler from the project directory if using the
command in that file.

Headings become topics. The converter handles common emphasis, code,
lists, quotes, tables and internal heading links. External links include
the address as text. IPF highlights approximate inline formatting, and
complex nested Markdown may remain literal. Use standalone image lines
such as `![Diagram](images/example.bmp)` with relative paths inside the
document folder. Other images are represented by their descriptions.
The converter never downloads remote images.

## Recover an INF or HLP book as IPF

```sh
make inf2ipf
macos/build/bin/inf2ipf manual.inf manual.recovered
```

Omit the second argument to use the input name with a `.recovered` extension.
The destination must be new. It receives UTF-8 `book.ipf`, recovered bitmaps
and a `README.txt` with the matching rxipfc command.

The command and the viewer’s Export IPF action both embed
[inf2ipf.crexx](crexx/inf2ipf.crexx). It reconstructs markup, resolves
resources and links, escapes text and selects the compiler profile.
[inf_reader.crexx](crexx/inf_reader.crexx) also reads resource and index
tables for export. The [native host](crexx/project.c) stages the output
and publishes it only when the project is complete. The VM bridge
limits each of the input and output text buffers to 64 MiB. Bitmap files
are separate. See the [recovery notes](macos/README.md) for limitations.

## Read DjVu scans

Open a single-page or bundled `.djvu` or `.djv` file with Command-O.
The contents pane uses internal page-number bookmarks when available.
The arrow keys and Page Up and Page Down go through every page.
Use **Show OCR text** to switch between the scan and its embedded text.
Search switches to the text view to highlight matches. Clear the query to
return to the previous view. Markdown export uses the embedded text.

The [cREXX decoder](crexx/djvu_reader.crexx) implements the container, BZZ
compression, Z′ arithmetic coding, JB2 symbol dictionaries and foreground
masks, FGbz palettes, text and bookmarks. The decoder packs six symbol
pixels per printable byte for transfer to the C host and storage in the
dictionary cache. The host draws directly from these packed symbols into
monochrome or RGB pages. No external DjVu library or converter is required. See the
[DjVu v3 specification](https://www.epapyrus.jp/docs/techinfo/DjVu3Spec.pdf),
especially sections 8 and 11–13.

Pages fit the viewing area automatically. Use the size controls to zoom
relative to that fit. Full-resolution monochrome scans use a one-bit cache
and the viewer starts preparing the next page after 250 ms on the current
page. A separate background worker can decode it while the visible page
is still rendering. Both workers reuse the same read-only symbol dictionary
once decoded. If you advance during preloading, the viewer uses the work
already in progress. If decoding takes
longer than 100 ms, the viewer shows embedded OCR as plain text until
the scan is ready. Without OCR, it paints symbols as they arrive, with previews spaced at
least 160 ms apart after an initial 200 ms delay. Only the completed
raster enters the cache. A dense cover or a large shared dictionary can
take several seconds on first access. The viewer caches recently viewed
images and the engine reuses the most recent shared dictionary.
The prototype handles bundled version 1 directories and local numeric
bookmark targets. It skips photographic backgrounds and unsupported
foreground layers, including IW44, JPEG and MMR. The viewer indicates
partial rendering and offers embedded text when no mask is available.
Indirect documents are unsupported. Files are limited to 256 MiB and pages
to 64 million pixels. Decoder limits may also exclude unusually complex
symbols and large compressed text blocks.

Run `make engine-check` for the portable decoder tests and
`make -C macos djvu-check` for the viewer integration tests.

## PDF and DjVu appearance

Use the half-filled circle in the page toolbar to choose **Automatic** (the
default, following macOS), **Light** (original page) or **Dark** (charcoal
paper and pale text). The viewer remembers this preference across launches.
Dark mode preserves saturated colours but can change grayscale photographs
and muted illustrations. Choose Light for colour-sensitive reading. The
setting affects only the display.

## Try the experimental PDF reader

On macOS, build the viewer and open the included IBM guide.

```sh
make
open -a "$PWD/macos/build/crxview.app" "$PWD"/macos/doc/Information_Presentation_Facility_Guide_and_Reference_199203.pdf
```

[The cREXX reader](crexx/pdf_reader.crexx) follows traditional cross-reference
tables (including the linearized guide's Prev chain), traverses the page
tree and interprets text-showing operators in uncompressed or FlateDecode
content streams. The host provides zlib decompression. Each page appears
as a topic in the portable API, with extracted UTF-8 text for search.
Use `inf_is_pdf` to distinguish these pages from INF and BookManager topics.

For supported single-stream pages, cREXX produces a portable drawing list
in `inf_page.drawing`. It handles paths, fills, strokes, transforms, grayscale
and RGB colors, and simple JPEG and Group 4 scan resources. Image commands
reference the original file by byte offset and length. The
[macOS renderer](macos/viewer/PDFGraphics.swift) uses the system Core Graphics
and ImageIO frameworks to draw these pages on demand. PDFKit supplies
selection, navigation and bookmark labels, and draws annotated pages and
pages with visible text or unsupported graphics. Try
searching for “Displaying Text and Graphics” in the guide. It has an OCR
layer. Scans without a text layer are viewable but have no searchable body.

If the portable parser cannot open a PDF, the macOS viewer also tries
PDFKit for the entire document, including search and bookmarks. This covers
files larger than 1 GiB and PDFs with compressed cross-reference streams
such as the cREXX Language Reference. The viewer supports up to 65,535 pages
when using PDFKit directly.

The portable parser targets unencrypted PDFs with classic cross-reference tables.
It does not support cross-reference streams, compressed object containers,
full font mapping, OCR generation or PDF-to-IPF conversion. Text extraction
can miss text or lose spacing, especially with custom fonts and complex
layouts. The portable parser limits files to 1 GiB and individual page content
streams to 8 MiB before and after decompression.

Run `make engine-check` for the portable parser tests and
`make -C macos pdf-check` for the IBM manual and PDFKit checks.

## Read IBM BookManager books

Open a .boo or .BOO file in the viewer.
[boo_reader.crexx](crexx/boo_reader.crexx) decodes BookManager 1.2 books with
single-byte CP500 dictionaries. It reads the directory, chained topic index,
prefix-compressed dictionary and logical records. The native bridge returns
UTF-8 lines from `boo_read` (release with `free`). A `#` line starts a topic
and `>` introduces a decoded display line or control. [boo_layout.crexx](crexx/boo_layout.crexx)
maps these to the same topics, blocks and links used for INF. It resolves
aliases and assigns portable font traits and reflow flags.

The viewer reflows prose and interprets common BookManager font controls for
headings, emphasis, underlining, citations, parameters and inline code. It uses
box characters, column spacing and example spans to identify fixed-width
blocks. Choose Monospaced Text to keep the original line breaks throughout.
The viewer supports search and follows
common contents, menu, index and in-text references to their target topics.
Embedded graphics, exact anchor positions, cross-book links
and IPF export are unsupported. Some special characters are approximated.
The format reference is the [Geist BOO documentation](https://github.com/cyberdotgent/geist/tree/main/doc/boo-spec).

Run the optional integration tests on a local directory of books with

```sh
make boo-check BOO_DIR="/path/to/books"
```

## Interface for other native viewers

[inf_reader.crexx](crexx/inf_reader.crexx) decodes the HSP header, global dictionary,
table of contents and text cells. It reads a binary file by path.
`rxforge --emit-lib` exports a package descriptor. [inf.c](crexx/inf.c)
registers that package and the standard library, captures SAY output with
a context-local callback, and releases the VM before returning the handle.
The bridge initializes the static decimal provider once per process.

Build a standalone [Swift example](macos/viewer/Example.swift) and
run it on the bundled guide after `make crexx-check`.

```sh
make crexx-example
macos/build/inf-example macos/build/crxview.app/Contents/Resources/README.inf
```

Use [inf.h](crexx/inf.h) with the static engine and the runtime flags
in [forge.mk](crexx/forge.mk). On macOS, `make crexx-library` also builds
`macos/build/libinf.dylib` with the runtime linked in.

Open with `inf_open(path, &status)`, check for NULL and close with
`inf_close(book)`. Use .boo for BookManager, .pdf for PDF and .djvu or .djv for DjVu. Keep the
source file unchanged and accessible throughout the handle's lifetime.
Bitmap decoding and export read from it on demand.

- `inf_title` and `inf_get_page` return borrowed UTF-8 data valid until
  close. Topic indices are zero-based. Each page exposes its heading,
  outline level, hidden state, text, automatic links and ordered blocks.
- Blocks provide fixed-width and reflow flags, image offsets and spans.
  Span ranges use UTF-8 byte positions. A zero code denotes a link.
  Font spans retain the original code and include a bit mask of traits.
- `inf_search` returns one UTF-8 line per hit with a decimal topic index,
  a space and an excerpt. Search folds case and common Latin accents.
  `inf_is_markdown` identifies Markdown input. For each Markdown page,
  `markdown_styles` gives the block types and `blocks` retains inline markup.
  For image blocks, `image_fit` indicates whether to fit the artwork to the reading width.
  `inf_bitmap` returns a complete OS/2 BMP from [bitmap.crexx](crexx/bitmap.crexx).
  Release both results with `free`.
- `inf_recover` exports INF or HLP into a new directory. A nonzero
  result indicates failure. BookManager export is unsupported.

Legacy `inf_topic_title` and `inf_topic_text` use the book's code page
(UTF-8 for BookManager). Copy each result before the next legacy text call.
Use the handle from one thread at a time.

## Low-level INF records

`inf_records(book, &count)` returns a borrowed array of signed 64-bit
integers valid until close. BookManager, PDF and DjVu handles have no HSP records.
[inf_layout.crexx](crexx/inf_layout.crexx) assembles the rich pages from
the events, including word spacing, link spans and literal blocks. It
decodes CP437 and CP850 text. The native host handles other legacy codecs,
the compatibility API and index text.

1. The seven header fields are topic count, topic table offset, cell count,
   cell table offset, dictionary count, dictionary offset and NLS offset.
2. Each dictionary entry gives start and exclusive end byte offsets into
   the original book.
3. Each topic gives heading start and exclusive end, hidden flag, level,
   cell count and that many zero-based cell IDs.
4. Each cell gives a sequence of events terminated by zero. Positive values
   are one-based dictionary IDs resolved through the cell's local dictionary.

| Event | Meaning | Following integer |
| --- | --- | --- |
| -1 | Paragraph | |
| -2 | Ignored control | |
| -3 | Toggle automatic spacing | |
| -4 | Newline | |
| -5 | Explicit space | |
| -6 | Close link | |
| -7 | Open link | Zero-based topic ID |
| -8 | Automatic link | Zero-based topic ID |
| -9 / -10 | Begin / end fixed-width text | |
| -11 | Image | Offset relative to image section |
| -12 | Fitted image | Offset relative to image section |

Status 1 indicates invalid or unreadable data, 2 a resource limit
(including eight million tokens per book), 3 a runtime failure and 4 a
project filesystem error. The engine materializes rich pages at open time
so navigation and search can reuse them.
