# crxview for Windows ARM64

This unpackaged C# / WinUI 3 viewer opens OS/2 INF and HLP, IBM BookManager 1.2 (.boo), PDF and DjVu (.djvu or .djv). Use Ctrl+O to open a book and Ctrl+F to search. Use the Text button on PDF and DjVu pages to switch between the page and its available text. A− and A+ adjust page zoom or text size.

Windows renders PDF pages. The portable reader indexes supported classic PDF content streams in the background. Search is limited to page titles if text extraction fails, including for cross-reference streams. DjVu supports JB2 foreground masks, palettes, rotation and existing OCR. Background photo layers are omitted. INF images remain placeholders. Export and automatic subwindows are unavailable.

Use the **Page appearance** toolbar button to select Automatic, Light or Dark for the reading pane. Automatic follows Windows. The viewer remembers this preference in `%LOCALAPPDATA%\crxview\appearance.txt`. Dark mode adjusts PDF and DjVu paper and ink while retaining saturated colors.

## Build and launch

Use PowerShell with the ARM64 .NET 9 SDK, Visual Studio 2022 WinUI tools and a Windows SDK. The first GUI build needs access to NuGet.org. Follow the [native CMake setup](../README.md#build-with-cmake) for LLVM-enabled cREXX and static zlib. The script uses `CREXX_BIN` if set, otherwise it selects `build\crexx-llvm\bin`. Set `ZLIB_ROOT` to override the local `build\zlib` prefix.

From the crxview checkout run

```powershell
.\windows\build.ps1 -Run
```

Open `crexx\compiler\test\reference\links.inf`. Select the link “hello” to visit “World” and use Back to return. Search for “Footer” to find the second topic. The executable also accepts a file path as its single argument.

Run `.\windows\build.ps1 -TestOnly` to compile the reader and run the reference checks without WinUI. Add -DocumentTests to generate small BookManager, PDF and DjVu fixtures with Python 3 and test the same readers as the viewer.

## Runtime

Keep the Release directory together, including `crxview_engine.dll`. The viewer requires the ARM64 .NET 9 runtime. No cREXX installation, external VM, LLVM SDK or loose reader bytecode is needed to run it.

The viewer calls the C API in `crexx/inf.h` through .NET interop. It copies UTF-8 topics and links, then closes the native book. DjVu keeps a native handle for on-demand rasterization until the document closes. Windows renders PDF pages and the engine extracts searchable text when supported.

The engine runs in the viewer process. Cancellation discards stale results and stops queued work. An active native call finishes before the next decode starts. The reader accepts up to 64 MiB for INF/HLP or 256 MiB for the other formats. Windows can still display PDF pages when text extraction is unavailable.
