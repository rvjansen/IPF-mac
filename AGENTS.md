# Repository Guidelines

## Project Structure

- `crexx/` contains the portable readers, layout modules, and exporters. The C bridge in `inf.c` exposes the API declared in `inf.h`. Keep public symbols in sync with `crexx/exports`.
- `crexx/compiler/` contains the standalone IPF compiler, `rxipfc.crexx`, and its tests under `test/`.
- `macos/viewer/` contains the SwiftUI app, native page views, sample book source, and icon assets. Run `sh macos/viewer/icon.sh` after changing `INFReader.png`.
- `macos/test/` holds Swift integration checks and positive and negative IPF fixtures in `pos/` and `neg/`.

## Build and Run

Run commands from the repository root. Put `rxc`, `rxas`, and `rxforge` from the same cREXX CMake build on `PATH`. Use matching runtime libraries and headers. Override `CREXX_BIN` and `CREXX_SRC` if detection fails.

- `make` builds the macOS app and all three command-line tools.
- `open macos/build/infviewer.app` launches the local build.
- `make engine BUILD=build` builds the portable tools without Swift.
- `make rxipfc` builds only the IPF compiler.

## Coding Style

Follow nearby code. Use two spaces for cREXX blocks, four spaces for C and Swift, and tabs for Make recipes. Use lowercase module names such as `djvu_reader.crexx`, the `inf_` prefix for public C functions, and UpperCamelCase for Swift types. Keep portable format logic in cREXX and platform-specific presentation in Swift.

## Testing

- Run `make engine-check` for C API assertions and Python fixture and export tests.
- Run `make viewer-check` for viewer integration checks, including PDF and DjVu. Use `make -C macos djvu-check` for focused DjVu work.
- Run `make check` for viewer, compiler round-trip, and IPF fixture checks.

Add regression cases alongside the affected tests. Follow names such as `CheckDjVu.swift` and `test_markdown.py`. For decoder optimisations, compare raster dimensions, bit depth, and pixel bytes against the previous build.

## Commits and Pull Requests

Use short imperative subjects such as “Speed up DjVu decoding”. Separate unrelated changes. Describe user-visible effects, link related issues, and list checks run. Include screenshots for visual changes and before-and-after timings for performance work. Exclude generated build products and personal sample documents.
