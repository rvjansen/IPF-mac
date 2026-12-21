# crxview for Windows ARM64

This unpackaged C# / WinUI 3 viewer opens OS/2 INF and HLP, IBM BookManager 1.2 (.boo), PDF and DjVu (.djvu or .djv). Use Ctrl+O to open a book and Ctrl+F to search. Use the Text button on PDF and DjVu pages to switch between the page and its available text. A− and A+ adjust page zoom or text size.

Windows renders PDF pages. The portable reader indexes supported classic PDF content streams in the background. Search is limited to page titles if text extraction fails, including for cross-reference streams. DjVu supports JB2 foreground masks, palettes, rotation and existing OCR. Background photo layers are omitted. INF images remain placeholders. Export and automatic subwindows are unavailable.

Use the **Page appearance** toolbar button to select Automatic, Light or Dark for the reading pane. Automatic follows Windows. The viewer remembers this preference in `%LOCALAPPDATA%\crxview\appearance.txt`. Dark mode adjusts PDF and DjVu paper and ink while retaining saturated colors.

## Build and launch

Use PowerShell with the ARM64 .NET 9 SDK, Visual Studio 2022 WinUI tools and a Windows SDK. The first GUI build needs access to NuGet.org. The script expects the Windows cREXX build in the sibling directory `crexx_release\bin`. Set `CREXX_BIN` to an absolute path for another installation.

From the crxview checkout run

```powershell
.\windows\build.ps1 -Run
```

Open `crexx\compiler\test\reference\links.inf`. Select the link “hello” to visit “World” and use Back to return. Search for “Footer” to find the second topic. The executable also accepts a file path as its single argument.

Run `.\windows\build.ps1 -TestOnly` to compile the reader and run the reference checks without WinUI. Add -DocumentTests to generate small BookManager, PDF and DjVu fixtures with Python 3 and test the same readers as the viewer.

## Runtime

The script compiles the portable INF, BookManager, PDF and DjVu modules using rxc and rxas and copies their bytecode beside the executable. Each open runs the trusted local rxvm.exe in a temporary directory on a snapshot of the book. Keep the matching cREXX bin directory and .NET 9 runtime installed. This build uses the VM because the local rxforge lacks the LLVM plugin required by the native archive build.

Reader.cs interprets the reader's numeric events for text display and links. The native inf.c bridge and inf_layout.crexx are not used in this version. The VM accepts up to 64 MiB for INF/HLP or 256 MiB for other formats, with additional record, text and execution-time limits.
