# infviewer

The [macOS viewer](macos/README.md) uses cREXX readers for OS/2 INF, HLP
and IBM BookManager books, with a SwiftUI interface. Run the following
commands from the repository root.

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

## Build the viewer on macOS

Use Xcode and a matching crexx CMake build with its `bin` on PATH.
The bridge uses internal VM headers. The build looks up the source tree
in the CMake cache next to that build's `bin` directory. Override
`CREXX_SRC` and `CREXX_BIN` if needed. Keep `rxc`, `rxas`, `rxforge`,
headers and runtime archives from the same build. Rebuild the archive
after switching crexx versions.

```sh
make crexx-check
open macos/build/infviewer-crexx.app
```

Use `make viewer` for the standalone app and `make viewer-check` for the
reader tests. The aliases `make crexx-viewer` and `make crexx-check` are
also available. The app links the reader and runtime statically and uses
rxipfc to build its sample. Run `make check` for compiler comparisons,
reader tests, bitmap extraction and export round trips.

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
The [macOS adapter](macos/viewer/Recover.swift) supplies decoded records,
extracts bitmaps and publishes the completed directory. The VM bridge
limits each of the input and output text buffers to 64 MiB. Bitmap files
are separate. See the [recovery notes](macos/README.md) for limitations.

## Read IBM BookManager books

Open a .boo or .BOO file in the viewer.
[boo_reader.crexx](crexx/boo_reader.crexx) decodes BookManager 1.2 books with
single-byte CP500 dictionaries. It reads the directory, chained topic index,
prefix-compressed dictionary and logical records. The native bridge returns
UTF-8 lines from `boo_read` (release with `free`). A `#` line starts a topic
and `>` introduces a decoded display line or control. The Swift adapter maps
these to the same topics, blocks and links used for INF.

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
run it on the generated sample after `make crexx-check`.

```sh
make crexx-example
macos/build/inf-example macos/build/infviewer-crexx.app/Contents/Resources/Sample.inf
```

For a separate native client use `make crexx-library` and link
`macos/build/libinf.dylib` with [inf.h](crexx/inf.h). The macOS build
links the runtime into the dylib. Porting the build to another OS will
require adapting the runtime link flags and library packaging.

Open with `inf_open(path, &status)`, check for NULL and close with
`inf_close(book)`. Use `inf_topic_count` and zero-based `inf_topic_title`
and `inf_topic_text`. Copy each returned C string before the next title or
text call. Strings are in the book's code page from `inf_code_page` (0 and
65001 mean UTF-8). Plain text omits link metadata and image contents.
Keep the source file unchanged while using the handle. Use the handle
on one thread at a time.

## Rich viewer records

`inf_records(book, &count)` returns a borrowed array of signed 64-bit
integers valid until close. The SwiftUI viewer uses these for rich layout.

1. The seven header fields are topic count, topic table offset, cell count,
   cell table offset, dictionary count, dictionary offset and NLS offset.
2. Each dictionary entry gives start and exclusive end byte offsets into
   the original book. The host converts these bytes using the book code page.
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

Open status 1 indicates invalid or unreadable data, 2 a resource limit
(including eight million tokens per book), and 3 a runtime failure.

The [Swift adapter](macos/viewer/Crexx.swift) caches cell events so search
and navigation can reuse them. Swift still handles code pages, spacing,
block layout, image decoding, search and export. The prototype reads all
cells synchronously at open time, including unused ones. Large books can
take longer to open and require more memory than the original lazy reader.
