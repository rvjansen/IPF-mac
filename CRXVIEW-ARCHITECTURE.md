# One cREXX engine on macOS, Windows and iPadOS

crxview uses the same nine cREXX application modules on all three platforms.
The desktop builds use ahead-of-time compilation. The iPad build embeds
the modules as bytecode and runs them with the cREXX mobile interpreter.
The iPad port required no changes to those nine cREXX source files.

A concrete example is DjVu. When you turn a page on an iPad, the same
cREXX source used on Windows and macOS decodes the JB2 foreground image.
Swift handles the gesture and displays the resulting pixels.

## Shared application modules

| Source in the crexx directory | Responsibility | Lines |
|---|---|---:|
| [inf_reader.crexx](crexx/inf_reader.crexx) | Read OS/2 INF and HLP dictionaries, topics and encoded cells | 152 |
| [inf_layout.crexx](crexx/inf_layout.crexx) | Build formatted text and links, search titles and text | 154 |
| [boo_reader.crexx](crexx/boo_reader.crexx) | Decode IBM BookManager 1.2 books with single-byte dictionaries | 214 |
| [boo_layout.crexx](crexx/boo_layout.crexx) | Resolve chapter references and interpret formatting controls | 202 |
| [djvu_reader.crexx](crexx/djvu_reader.crexx) | Decode JB2 foregrounds, shared symbols and palettes, extract existing OCR text | 787 |
| [pdf_reader.crexx](crexx/pdf_reader.crexx) | Parse classic PDF cross-reference tables, page trees and supported content streams | 442 |
| [bitmap.crexx](crexx/bitmap.crexx) | Decompress embedded OS/2 artwork and produce BMP data | 109 |
| [inf2ipf.crexx](crexx/inf2ipf.crexx) | Reconstruct editable IPF from decoded book records | 168 |
| [markdown.crexx](crexx/markdown.crexx) | Format decoded content as Markdown | 119 |
| **Total** | **Nine cREXX application modules** | **2,347** |

Compare the module lists in the [desktop Make build](crexx/engine.mk),
[desktop CMake build](cmake/Engine.cmake) and [iPad build](ipad/CMakeLists.txt).
All three also use the cREXX standard library and class library.

## Two execution models

| Stage | macOS | Windows | iPadOS |
|---|---|---|---|
| Compiler and assembler | rxc and rxas | rxc and rxas | rxc and rxas on the build Mac |
| Execution | rxforge native AOT | rxforge native AOT | rxlean interpreting embedded RXBIN |
| Tested or targeted processors in this comparison | ARM64 | ARM64 and x64 | ARM64 |
| Native interface | SwiftUI and AppKit | C# and WinUI 3 | SwiftUI and UIKit |
| PDF display | PDFKit | Windows PDF renderer | PDFKit |

On desktops, rxforge produces native libraries from the assembled modules.
On iPad, [embed.py](ipad/embed.py) turns RXBIN files into constant byte arrays
compiled into the app. The same C bridge loads these arrays from memory.
The iPad build selects the INF_BYTECODE branch and skips registration of
desktop native code. Module autoloading is disabled.

The standalone [rxipfc compiler](crexx/compiler/rxipfc.crexx) is another
cREXX program. On the Mac it builds the bundled guide from README.ipf.
It is separate from the nine modules and does not run on the iPad.

## Shared C code and native interfaces

The [C API](crexx/inf.h) supplies the common boundary for Swift and C#.

| Shared implementation | Responsibility | Lines |
|---|---|---:|
| [inf.c](crexx/inf.c) | VM integration, book and page lifetimes, buffers, encoding conversion, decompression support, caches and API calls | 1,020 |
| [project.c](crexx/project.c) | Project recovery and filesystem operations | 129 |
| **Total** | | **1,149** |

The nine cREXX modules and two C files total **3,496 physical lines**.
That gives roughly **67% cREXX and 33% C** for this specific source set.
The count includes comments and blank lines. It excludes headers, runtime
and library sources, native viewers, build tools, tests and the IPF compiler.
It measures source volume, not execution time or the entire application.

At this snapshot the iPad-specific [Reader.swift](ipad/Reader.swift) has
340 lines. It handles file access, navigation, gestures, appearance,
PDFKit presentation and integration with the document model. The two
Apple viewers also compile these same Swift files.

| Shared Apple source | Role |
|---|---|
| [Book.swift](macos/viewer/Book.swift) | Own the engine handle and expose topics, pages, search and export to Swift |
| [Bitmap.swift](macos/viewer/Bitmap.swift) | Convert decoded bitmap data into native images |
| [Page.swift](macos/viewer/Page.swift) | Display styled text, links, search highlights and embedded artwork |
| [DjVuPage.swift](macos/viewer/DjVuPage.swift) | Schedule decoding, cache scans and display previews and finished pages |

To refresh the snapshot, run this command from the repository root.

```sh
wc -l crexx/*.crexx crexx/inf.c crexx/project.c ipad/Reader.swift
```

## Where platform behaviour differs

- **PDF.** The portable reader handles supported classic PDFs. Native APIs
  render pages. Apple viewers can fall back to PDFKit for text and search.
- **Search.** The Apple viewers use the portable search path for books opened
  by the engine. [Windows](windows/Reader.cs) searches decoded titles and
  bodies in C#.
- **DjVu.** The supported foreground decoder is shared. Photographic
  background layers are omitted. OCR extraction reads existing text.
- **Artwork and export.** The Windows viewer currently uses placeholders
  for INF images. The Windows and iPad interfaces do not expose all the
  export capabilities included in the engine.
- **Appearance and input.** Each platform implements its own controls.
  The iPad uses touch gestures and a display filter for dark PDF and DjVu
  pages. Colours can differ from the macOS filter.

## iPad App Store assessment

The current architecture is a reasonable candidate for App Store submission.
The interpreter executes a fixed set of application modules shipped inside
the signed build. A reader opens documents as data. The interface offers
no mechanism for users to install scripts, plug-ins or replacement readers.

[App Review Guideline 2.5.2](https://developer.apple.com/app-store/review/guidelines/#software-requirements)
requires a self-contained app and restricts code that adds or changes
functionality. Section 3.3.1(B) of the
[Apple Developer Program License Agreement](https://developer.apple.com/support/terms/apple-developer-program-license-agreement/)
also places conditions on downloading interpreted code. The current reader
does not depend on downloading code or on an educational exception.
Reassess these rules before adding downloadable modules or document macros.

### Before submission

1. Build and validate a Release archive for App Store Connect. The existing
   [device installer](ipad/install.sh) builds a development-signed Debug app.
   Follow Apple's [build upload instructions](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds).
2. Audit the final app and linked runtime for required-reason APIs. The
   inspected development bundle lacked PrivacyInfo.xcprivacy. Check the
   appearance preference stored through AppStorage and the stat and lstat
   references in the linked executable. Declare applicable approved reasons
   based on actual use. See [Apple TN3183](https://developer.apple.com/documentation/technotes/tn3183-adding-required-reason-api-entries-to-your-privacy-manifest).
3. Provide a privacy policy in the app and App Store Connect, complete the
   privacy disclosures and check third-party licence notices. See
   [App Review Guideline 5.1.1](https://developer.apple.com/app-store/review/guidelines/#privacy).
4. Replace the desktop-specific welcome instructions with iPad guidance.
   Test the distribution build through TestFlight with representative files.
   Explain the embedded runtime to App Review.

### Suggested App Review note

> crxview reads INF, HLP, BookManager, PDF and DjVu documents. Its cREXX
> interpreter runs application bytecode compiled and embedded in the signed
> app at build time. The app does not download additional code or run
> user-supplied scripts. Files selected through the document picker are
> parsed as document data. Open the bundled guide to try navigation and
> search without an account or external files.

Apple makes the final review decision. This assessment covers the current
design and does not represent approval of a distribution build.
