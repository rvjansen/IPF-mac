:userdoc.
:title.crxview
:h1 res=1.Welcome to crxview
:p.Press Command&plus.O or click the folder to open an OS/2 INF or HLP file, an IBM BookManager book, a Markdown document, a PDF or a DjVu scan.
:p.On Mac, use the Window menu to switch between publications. Choose Detach Tab to compare two books side by side, or Open Copy in Separate Instance to open the current book again. Closing the last window quits the app.
:p.Use the sidebar to select a topic. Click the plus beside a chapter to reveal its contents. Press Command&plus.F to search the whole book, including folded chapters. Press Return to open the first match.
:p.Use the right or down arrow to advance and the left or up arrow to go back one page. Page Down and Page Up work too. Click the curved arrow to return after following a link.
:p.:link reftype=hd res=12.See the macOS viewer:elink. Click the screenshot to see it at full size.
:p.:hp2.Reading and exporting:ehp2.
:p.:link reftype=hd res=2.OS/2 books and IBM BookManager:elink.
:p.:link reftype=hd res=3.PDF and DjVu scans:elink.
:p.:link reftype=hd res=13.Read Markdown on Mac:elink.
:p.:link reftype=hd res=5.Export text and tables as Markdown:elink.
:p.:link reftype=hd res=6.Recover an editable IPF project:elink.
:p.:hp2.Building and extending crxview:ehp2.
:p.:link reftype=hd res=7.Compile a book with rxipfc:elink.
:p.:link reftype=hd res=8.Build the viewer and portable tools:elink.
:p.:link reftype=hd res=10.Use the native reader API:elink.
:h2 res=12.The macOS viewer
:artwork name='macos/viewer/Reader.bmp' fit.
:h1 res=2.OS/2 books and IBM BookManager
:p.Click an underlined reference or footnote to follow it. Adjust the text size with the toolbar buttons. Examples, diagrams and tables use a fixed-width font and scroll horizontally. Choose Monospaced Text to preserve line breaks across the topic.
:p.The BookManager reader supports .boo books in version 1.2 with single-byte CP500 dictionaries. It reflows prose, interprets common font controls and follows contents, menu, index and in-text references.
:p.Some characters are approximated. Embedded BookManager graphics, precise anchor positions, links between books and IPF recovery from BookManager are unsupported.
:p.To test a local collection, run this command from the repository root.
:xmp.
make boo-check BOO_DIR="/path/to/books"
:exmp.
:h1 res=3.PDF and DjVu scans
:p.Use the gear menu on Mac or iPad to choose Automatic, Light, Dark or Dark Interface, Light Pages. The last option keeps the controls dark and the document light. Automatic follows the system appearance. Dark mode preserves saturated colours but can change the appearance of photographs. Choose Light for the original colours. The setting affects only the display.
:p.On Mac, choose Two Pages in Reading Settings for PDF, DjVu or BookManager. Click midway along the left or right edge of the reading area to go back or forward a page or pair. Swipe horizontally or vertically to turn pages. If the page extends beyond the window in that direction, the swipe scrolls within the page. Only mouse and trackpad swipes slide the pages. Keyboard and toolbar navigation is instant. On iPad, turn to landscape to read two PDF or DjVu pages or two BookManager topics side by side. Swipe to turn both pages. Tap the gear to change the layout for each format or turn off the page curl.
:p.For slow covers, enable Open DjVu on Page 2 in the crxview gear menu. Reopen the book to start on page 2. In landscape, pages 2 and 3 appear together. Turn back to see the cover.
:p.PDF support is experimental. The portable reader handles unencrypted files with classic cross-reference tables. It extracts text from plain and FlateDecode streams. Custom fonts and complex layouts can affect text spacing and search results.
:p.On macOS, Core Graphics draws supported paths and scans. PDFKit provides selection, bookmarks and a fallback for annotated pages, text and more complex files. Search requires an existing text layer.
:p.Try searching for "Displaying Text and Graphics" in the included IBM guide.
:xmp.
open -a "$PWD/macos/build/crxview.app" \
  macos/doc/Information_Presentation_Facility_Guide_and_Reference_199203.pdf
:exmp.
:p.:link reftype=hd res=4.Read DjVu scans and OCR text:elink.
:h2 res=4.DjVu scans and OCR text
:p.Open a single-page .djv or bundled .djvu file. Pages fit the window automatically. Use the size controls to zoom. Choose Show OCR text to read embedded text. Search switches to this view. Clear the query to return to the scan.
:p.If decoding takes longer than 100 ms, crxview shows available OCR text until the scan is ready. Without text, symbols appear progressively. After 250 ms another worker starts preparing the next page. Both workers share decoded dictionary symbols.
:p.The cREXX decoder handles JB2 foreground masks, FGbz colours, text and local bookmarks. It packs six pixels per printable byte. Photographic backgrounds and IW44, JPEG and MMR layers are omitted. Indirect documents are unsupported.
:p.DjVu files are limited to 256 MiB and pages to 64 million pixels. The portable PDF parser limits files to 1 GiB and page streams to 8 MiB before and after decompression.
:h1 res=13.Read Markdown on Mac
:p.Open a UTF-8 .md or .markdown file. Headings appear in Contents. Click a heading or follow a link to jump to a section. Press Command&plus.F to search the displayed text.
:p.To turn one section at a time, open Reading Settings and switch off Continuous Markdown. Use the arrows or swipe to move between sections.
:p.Click Copy above a code example to copy its contents. Scroll sideways to read wide tables. Task list boxes show their saved state.
:p.Click an image to enlarge it, then click again to fit it to the page. Local images can be in the document folder or a subfolder. Remote images are not downloaded.
:p.Choose Export IPF or press Shift&plus.Command&plus.E to create an editable IPF project from Markdown. The command-line equivalent is
:xmp.
md2ipf notes.md notes.recovered
cd notes.recovered
rxipfc --utf8 book.ipf book.inf
:exmp.
:p.Use a new directory. Standalone local BMP images are copied into the project. Other images use their descriptions.
:h1 res=5.Export text and tables as Markdown
:p.Choose Export Markdown from the Export menu or press Shift&plus.Command&plus.M. The command-line tool uses the same cREXX formatter.
:xmp.
make book2md
macos/build/bin/book2md manual.inf
macos/build/bin/book2md reference.boo reference.md
macos/build/bin/book2md scans.djvu scans.md
macos/build/bin/book2md searchable.pdf -
:exmp.
:p.Omit the destination to create a sibling .md file. The tool refuses to overwrite an existing file. Use a single dash for standard output.
:p.INF and BookManager exports retain heading levels and link text. Regular tables use the first row as the header. Irregular grids and fixed-width examples become fenced blocks. Artwork is omitted.
:p.PDF and DjVu exports use existing text or OCR layers. Page numbers become headings. Pages without text are skipped. The exporter cannot perform OCR.
:h1 res=6.Recover an editable IPF project
:p.Open an INF or HLP book and press Shift&plus.Command&plus.E. Choose a parent directory for the new project. The command-line equivalent is
:xmp.
make inf2ipf
macos/build/bin/inf2ipf manual.inf manual.recovered
:exmp.
:p.Omit the destination to use the original name with a .recovered extension. The directory must be new. It receives a UTF-8 book.ipf, recovered bitmaps and a README.txt with the command to rebuild the book.
:p.The exporter reconstructs markup, links and resource identifiers. It publishes the folder once the project is complete. Input and output text buffers are each limited to 64 MiB. Bitmap files are separate.
:p.:link reftype=hd res=7.Compile the recovered source:elink.
:h1 res=7.Compile a book with rxipfc
:p.The cREXX compiler builds OS/2 INF and HLP books. Run these commands from the repository root.
:xmp.
make rxipfc
macos/build/bin/rxipfc crexx/compiler/test/hello.ipf macos/build/hello.inf
macos/build/bin/rxipfc --utf8 README.ipf macos/build/README.inf
:exmp.
:p.To include a screenshot, save it as an uncompressed 24-bit BMP. Add fit to scale it to the reading width. Click the image in crxview to see it at full size and click again to fit it to the page.
:xmp.
&colon.artwork name='screenshot.bmp' fit.
:exmp.
:p.Use separate source and output files. The compiler overwrites the destination on success. A .hlp extension selects help output. The default source encoding is UTF-8 and the default output is CP850.
:p.The app includes language and entity files for the legacy Open Watcom ipfc. To use them with a separately installed copy, set WIPFC in your shell.
:xmp.
export WIPFC="$PWD/macos/build/crxview.app/Contents/Resources/share/ipfc"
:exmp.
:p.rxipfc has built-in English defaults. Opening this guide requires no external compiler.
:h1 res=8.Build crxview on macOS
:p.Install Xcode and put rxc, rxas and rxforge from the same cREXX build on PATH. Use the matching VM headers and runtime archives. Run commands from the repository root.
:xmp.
make
open macos/build/crxview.app
:exmp.
:p.The build creates the app, its ZIP archive and four command-line tools. It compiles README.ipf into the guide you are reading. Use make viewer to rebuild the app.
:xmp.
make viewer-check
make -C macos pdf-check
make -C macos djvu-check
make check
:exmp.
:p.The full checks cover reader behaviour, compiler comparisons, bitmap extraction and export round trips.
:p.:link reftype=hd res=9.Build the engine without Swift:elink.
:h2 res=9.Build the engine without Swift
:p.Use a C compiler, Make, zlib development files and a matching cREXX CMake build. The bridge locates VM headers through the adjacent CMake cache. Override CREXX_SRC and CREXX_BIN if needed. Use a fresh build directory after switching versions.
:xmp.
make engine BUILD=build
make engine-check BUILD=build
:exmp.
:p.This builds libinf.a and the rxipfc, inf2ipf, md2ipf and book2md tools. Engine checks cover search, links, artwork and export. Linux and Windows builds still need validation. Windows rules assume a GNU-compatible toolchain with a POSIX shell.
:h1 res=10.Native reader API
:p.Use crexx/inf.h with the static engine and runtime flags in crexx/forge.mk. On macOS, make crexx-library builds libinf.dylib. To try the Swift example, build the viewer first.
:xmp.
make crexx-example
macos/build/inf-example macos/build/crxview.app/Contents/Resources/README.inf
:exmp.
:p.Open a book with inf_open(path, &amp.status), check for NULL and close it with inf_close(book). Keep the file accessible and unchanged while the handle is open.
:p.inf_title and inf_get_page return borrowed data valid until close. Topics use zero-based indices. Blocks expose fixed-width and reflow flags, image offsets and UTF-8 byte spans. A zero span code denotes a link.
:p.inf_search returns one line per hit with a topic index and excerpt. inf_bitmap returns an OS/2 BMP. Release both results with free. inf_recover writes a new IPF project and returns zero on success.
:p.The legacy topic text and title calls use the book code page. Copy their output before the next legacy call.
:p.:link reftype=hd res=11.Inspect low-level INF records:elink.
:h2 res=11.Low-level INF records
:p.inf_records(book, &amp.count) returns borrowed signed 64-bit integers until close. Only HSP books expose these records.
:p.The header contains the topic count and table offset, cell count and table offset, dictionary count and offset, and code page. Dictionary entries give start and exclusive end offsets. Topic records include heading offsets, visibility, level and cell references.
:p.Positive cell values are dictionary entries. Zero ends a cell.
:table cols='10 29 32'.
:row.
:c.Event
:c.Meaning
:c.Following integer
:row.
:c.-1
:c.Paragraph
:c.
:row.
:c.-2
:c.Ignored control
:c.
:row.
:c.-3
:c.Toggle automatic spacing
:c.
:row.
:c.-4
:c.Newline
:c.
:row.
:c.-5
:c.Explicit space
:c.
:row.
:c.-6
:c.Close link
:c.
:row.
:c.-7
:c.Open link
:c.Zero-based topic ID
:row.
:c.-8
:c.Automatic link
:c.Zero-based topic ID
:row.
:c.-9 / -10
:c.Begin / end fixed-width text
:c.
:row.
:c.-11 / -12
:c.Image / fitted image
:c.Offset relative to image section
:etable.
:p.Status 1 indicates invalid or unreadable data, 2 a resource limit, 3 a runtime failure and 4 a project filesystem error.
:euserdoc.
