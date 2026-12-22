# crxview for Windows ARM64 and x64

This unpackaged C# / WinUI 3 viewer opens OS/2 INF and HLP, IBM BookManager 1.2 (.boo), PDF and DjVu (.djvu or .djv). Use Ctrl+O to open a book and Ctrl+F to search. Use the Text button on PDF and DjVu pages to switch between the page and its available text. A− and A+ adjust page zoom or text size.

Swipe horizontally over the reading pane with a touchpad or use horizontal mouse
scrolling to slide between pages. Zoomed pages keep horizontal panning. Arrow keys,
Page Up, Page Down and toolbar buttons change pages immediately. Turning off
animation effects in Windows also disables the slide.

Windows renders PDF pages. The portable reader indexes supported classic PDF content streams in the background. Search is limited to page titles if text extraction fails, including for cross-reference streams. DjVu supports JB2 foreground masks, palettes, rotation and existing OCR. Background photo layers are omitted. INF images remain placeholders. Export and automatic subwindows are unavailable.

Use the **Page appearance** toolbar button to select Automatic, Light or Dark for the reading pane. Automatic follows Windows. The viewer remembers this preference in `%LOCALAPPDATA%\crxview\appearance.txt`. Dark mode adjusts PDF and DjVu paper and ink while retaining saturated colors.

## Build and launch

Start from a 64-bit PowerShell session at the repository root. Install Git,
Python 3 on PATH, the .NET 9 SDK for the host, and Visual Studio 2022
with WinUI, a Windows SDK, C++ tools for the target, and CMake 3.25 or
newer with Ninja. The first build needs GitHub and NuGet access. Use a
short checkout path to leave room for generated files.

| Machine | Target | Command |
| --- | --- | --- |
| Windows 11 x64 | x64 | `.\windows\bootstrap.ps1` |
| Windows 11 ARM64 | ARM64 | `.\windows\bootstrap.ps1` |
| Windows 11 ARM64 | x64 | `.\windows\bootstrap.ps1 -Arch x64` |

For x64 builds on ARM64, include the x86/x64 C++ tools and the x64 .NET 9
runtime. The host SDK builds WinUI and Windows emulates the x64 cREXX tools
and reader checks. The reverse direction requires an ARM64 machine because
the bootstrap executes the newly built programs.

The script verifies the SHA-256 of the LLVM 20.1.8 MSVC archive, fetches
pinned zlib and cREXX sources, and uses the same static MSVC runtime for
the native dependencies and bridge. The initial download is about 1 GB
per architecture. Rerun the same command to reuse the build. Use `-Jobs 4`
to reduce parallelism or `-PrepareOnly` to fetch dependencies and build zlib.
`-CrexxSource C:\src\crexx` selects an existing cREXX checkout on first
configuration. CMake keeps using that source tree for subsequent builds.

The app is `build\<arch>\native\viewer\Release\CrxView.exe`, and the CLI
tools are in `build\<arch>\native\bin`. To select an existing environment,
use `.\crexx-env.ps1` in PowerShell or `crexx-env.cmd` in Command Prompt.
For x64 on ARM64 use `.\crexx-env.ps1 -Arch x64` or `crexx-env.cmd "" x64`.
The original explicit cREXX build-root argument is still supported.

For an incremental build and launch with the standalone script, use
`.\windows\build.ps1 -Run`. Add `-Arch x64` to target x64 explicitly.
This entry point places the app under `windows\bin\<platform>\Release`.

Open `crexx\compiler\test\reference\links.inf`. Select the link “hello” to visit “World” and use Back to return. Search for “Footer” to find the second topic. The executable also accepts a file path as its single argument.

Run `.\windows\build.ps1 -TestOnly` to compile the reader and run the reference checks without WinUI. Add -DocumentTests to generate small BookManager, PDF and DjVu fixtures with Python 3 and test the same readers as the viewer.

## Runtime

Keep the Release directory together, including `crxview_engine.dll`. The viewer requires the .NET 9 runtime for its target architecture. No cREXX installation, external VM, LLVM SDK or loose reader bytecode is needed to run it.

The viewer calls the C API in `crexx/inf.h` through .NET interop. It copies UTF-8 topics and links, then closes the native book. DjVu keeps a native handle for on-demand rasterization until the document closes. Windows renders PDF pages and the engine extracts searchable text when supported.

The engine runs in the viewer process. Cancellation discards stale results and stops queued work. An active native call finishes before the next decode starts. The reader accepts up to 64 MiB for INF/HLP, 256 MiB for DjVu and BookManager, and 1 GiB for PDF. Windows can still display PDF pages when text extraction is unavailable.
