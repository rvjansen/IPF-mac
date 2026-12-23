# crxview for Windows ARM64 and x64

Starting crxview without a file opens the bundled README.inf guide.
A file passed on the command line takes precedence. The shared guide describes
some macOS controls. On Windows use Ctrl+O to open a book and Ctrl+F to search.

This unpackaged C# / WinUI 3 viewer opens OS/2 INF and HLP, IBM BookManager 1.2 (.boo), PDF and DjVu (.djvu or .djv). Use the Text button on PDF and DjVu pages to switch between the page and its available text. A− and A+ adjust page zoom or text size.

Click or tap the left half of the reading pane to go back one page and the
right half to go forward. In two-page mode this turns the pair. Links jump
directly to their destinations. Zoomed pages keep their pan gestures.

Swipe horizontally over the reading pane with a touchpad or use horizontal mouse
scrolling to slide between pages. One gesture turns one page or pair. You can swipe
again after the 300 ms slide. Arrow keys,
Page Up, Page Down and toolbar buttons change pages immediately. Turning off
animation effects in Windows disables the slide by default. To enable it
only in crxview, open the gear menu and select **Slide even when Windows
animations are off**.

Windows renders PDF pages. The portable reader indexes supported classic PDF content streams in the background. Search is limited to page titles if text extraction fails, including for cross-reference streams. DjVu supports JB2 foreground masks, palettes, rotation and existing OCR. Background photo layers are omitted. INF images remain placeholders. Export and automatic subwindows are unavailable.

## Install the portable version

1. Download the ZIP from the project's **Actions → Build and package** artifacts.
   Choose **crxview-windows-x64.zip** for Intel or AMD PCs and
   **crxview-windows-arm64.zip** for Windows on Arm. Check **Settings → System →
   About → System type** if unsure.
2. The portable builds are unsigned. If you trust the source and have verified
   the download, right-click the ZIP and open **Properties → General**.
   If **Unblock** appears, select it and click **OK** before extracting.
3. Choose **Extract All** and select a folder you can write to.
4. Open the extracted folder and double-click **CrxView.exe**. Keep the files
   together. You do not need to install .NET or the Windows App SDK separately.

Unblocking removes the download marker. Smart App Control or your organization's
policies can still block unsigned applications. Leave those protections enabled.

## Sidebar and reading settings

The **Contents** tab lists topics or bookmarks. Select **Thumbnails** for page previews.
Search temporarily replaces either view. Clear the query to return to it.
Scans without bookmarks open in Thumbnails. PDF previews are available while
indexing runs. The portable reader recognizes classic PDF outlines with literal
titles and explicit page destinations. Other PDFs keep their previews.

Use the gear to turn on two-page reading separately for PDF, DjVu and
BookManager. The two panes scroll independently. Arrows, toolbar buttons
and horizontal swipes turn the pair. INF and HLP always show one topic.
To keep the cover separate, enable **Open DjVu on page 2** before opening
a multi-page scan. Turn back to see the cover. You can also disable swipes.

Choose Automatic, Light, Dark or Dark interface, light pages. Automatic
follows Windows. Dark pages adjust PDF and DjVu paper and ink while
retaining saturated colors. Preferences are saved in `%LOCALAPPDATA%\crxview`.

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

Keep the Release directory together, including `crxview_engine.dll`. The viewer includes the .NET runtime for its target architecture. Update the entire folder when a new build is available. No cREXX installation, external VM, LLVM SDK or loose reader bytecode is needed to run it.

The viewer calls the C API in `crexx/inf.h` through .NET interop. It copies UTF-8 topics and links, then closes the native book. DjVu keeps a native handle for on-demand rasterization until the document closes. Windows renders PDF pages and the engine extracts searchable text when supported.

The engine runs in the viewer process. Cancellation discards stale results and stops queued work. An active native call finishes before the next decode starts. The reader accepts up to 64 MiB for INF/HLP, 256 MiB for DjVu and BookManager, and 1 GiB for PDF. Windows can still display PDF pages when text extraction is unavailable.
