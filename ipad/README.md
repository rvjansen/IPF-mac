# crxview for iPad and iPhone

Tap the folder button to open INF, HLP, BookManager, Markdown, PDF or DjVu files
from Files, including iCloud Drive. The reader uses a temporary local copy
and leaves the original alone. Reopen a book after relaunching the app.
The initial book is the macOS guide, so some instructions describe desktop
controls. Use the sidebar for search and the toolbar for navigation and size.

On iPad, opening a file adds a tab. Tap a tab to switch documents or its ×
to close it. Use **Compare documents** at the right of the tab bar to keep
the current document on the left and choose another for the right. Each
pane has its own page controls and list button. Tap **End comparison** to
return to the right-hand document. Tabs last for the current session.

On iPhone, tap the list button to browse contents, thumbnails and search.
Choosing a result closes the sheet. Use Settings for text size or DjVu zoom.
The reader shows one page at a time in both orientations.

In the sidebar, choose **Contents** for bookmarks or topics and **Thumbnails**
for page previews. Files without bookmarks or topics open with thumbnails
alone. Tap a preview to jump to that page. Clearing a search restores the
previous sidebar view.

Markdown files (`.md` and `.markdown`) open as a continuous document.
Scroll through the text or use Contents, Previous and Next to jump between
headings. Turn off **Continuous Markdown** in Settings to read one section
at a time with page turns. Search uses the displayed text. Tap **Copy** on
a code block to copy its source, or tap an image to see it at full size.
Back returns to the previous section after following a link. Relative images
and links to other Markdown files require access to those files. Some Files
providers grant access only to the selected document.

Tap the right half of the reading area with a finger or Apple Pencil to
advance, or tap the left half to go back. In a spread, a tap turns the pair.
Swipe left or up to advance, and right or down to go back one page.
Taps, swipes and the Previous and Next buttons turn pages with a curl. Sidebar
selections, search results, links and Back jump directly to the destination.
Turn on Reduce Motion in accessibility settings to skip the animation.
On a long page, scroll to the bottom and swipe up again to advance.
At the top, swipe down to return to the previous page.
Wide content such as zoomed scans and code blocks keeps its horizontal
scrolling. Use the toolbar arrows when reading that content.

On iPad in landscape, PDF and DjVu pages appear in pairs, starting with pages 1–2.
BookManager shows two independently scrollable topics. A swipe or toolbar
arrow turns the pair. Portrait always shows one page. A final unpaired
page fills the reading area.

Open Settings (the gear) on iPad to enable or disable two-page reading separately
for PDF, DjVu and BookManager. You can also switch off Page Curl.
Enable **Open DjVu on Page 2** to avoid rendering a slow cover when opening
a book. The setting applies on the next open. Landscape pairs start at
pages 2–3, with page 1 available separately by turning back. Single-page
documents still open on page 1.

Use Page Appearance in Settings to choose Automatic, Light, Dark
or Dark Interface, Light Pages. The last choice keeps the controls and
sidebar dark while showing the document with its original colours.
Automatic follows the system appearance. The reader remembers the choice across launches.
Dark mode also changes the display of PDFs and DjVu scans. For original
photo and diagram colours, choose Light. The file stays unchanged.

The reader shares Book.swift, Page.swift, MarkdownPage.swift, bitmap support, the DjVu decoder
and the C bridge with macOS. PDFKit displays PDFs. The mobile rxlean
interpreter runs embedded RXBIN modules built on the Mac.

## Build and test

Use an Apple Silicon Mac with full Xcode, an iOS simulator runtime, CMake,
Ninja and Python 3. Use a matching cREXX host build and source checkout
with ports/mobile and the rxlean_lib target. Put the host build's bin
directory on PATH or set CREXX_BIN. Set CREXX_SRC if the host CMake cache
doesn't point to the source checkout.

From the repository root, run

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
sh ipad/build.sh
xcrun simctl list devices available
sh ipad/check.sh <simulator-UDID>
xcodebuild -project ipad/Swipe.xcodeproj -scheme Swipe -destination id=<simulator-UDID> -parallel-testing-enabled NO test
xcrun simctl io <simulator-UDID> screenshot build/reader.png
```

Replace the placeholder with an iPad or iPhone simulator identifier. The check boots
that simulator, installs build/sim/crxview.app and verifies the topic count,
first heading, text, search and links from the bundled book. It also checks
a local INF copy, Markdown anchors and search, PDF page count and DjVu decoding with generated fixtures. It leaves the reader
running. The UI test then relaunches the installed app and checks page
turns and navigation for the selected device. Run both commands for each device type. Update the expected
text in check.sh and SwipeTests.swift if README.ipf changes.

Run `sh ipad/build.sh device` to cross-compile build/device/crxview.app
for iOS or iPadOS 17 or later. The ad hoc signature is only for build verification.
Installing on hardware requires development signing and provisioning.


## Install on your iPad or iPhone

1. Sign in with your developer account under Xcode → Settings → Apple Accounts.
2. Connect an unlocked iPad or iPhone with USB, trust the Mac and enable Developer Mode
   in Settings → Privacy & Security. Restart and confirm when prompted.
3. From the repository root, run `sh ipad/install.sh TEAM_ID` with your
   Apple team identifier. This generates and opens
   `build/ipad-xcode/crxview.xcodeproj`. Select the crxview scheme and the
   physical device as destination. Verify the team under Signing & Capabilities,
   leave automatic signing on and press Command-R.
4. Repeat the device setup and select each additional device in Xcode.

For a command-line installation, find the physical device identifier with
`xcrun devicectl list devices` and run `sh ipad/install.sh TEAM_ID DEVICE_UDID`.
This authorizes Xcode to register the device and update provisioning, builds
the signed app, installs it and launches it. The team must be able to register
the bundle identifier `org.crexx.crxview.ipadtest`.

The generated Xcode project uses the device runtime and guide built by
`ipad/build.sh device`. Rerun the install script after engine or guide
changes. Use the separate simulator build above for simulator tests.
