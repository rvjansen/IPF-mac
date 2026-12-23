# Modified for native macOS support on 2026-12-18.
# Portions Copyright (c) 1983-2002 Sybase, Inc.  All Rights Reserved.
#
# This file contains Original Code and/or Modifications of Original Code as
# defined in and that are subject to the Sybase Open Watcom Public License
# version 1.0 (the 'License').  You may not use this file except in compliance
# with the License.  BY USING THIS FILE YOU AGREE TO ALL TERMS AND CONDITIONS OF
# THE LICENSE.  A copy of the License is provided with the Original Code and
# Modifications, and is also available at www.sybase.com/developer/opensource.
#
# The Original Code and all software distributed under the License are
# distributed on an 'AS IS' basis, WITHOUT WARRANTY OF ANY KIND, EITHER EXPRESS
# OR IMPLIED, AND SYBASE AND ALL CONTRIBUTORS HEREBY DISCLAIM ALL SUCH
# WARRANTIES, INCLUDING WITHOUT LIMITATION, ANY WARRANTIES OF MERCHANTABILITY,
# FITNESS FOR A PARTICULAR PURPOSE, QUIET ENJOYMENT OR NON-INFRINGEMENT.  Please
# see the License for the specific language governing rights and limitations
# under the License.
PREFIX ?= /usr/local
.PHONY: all tools clean install package check
all: tools viewer
tools: build/bin/rxipfc build/bin/inf2ipf build/bin/md2ipf build/bin/book2md
build/bin/inf2ipf build/bin/md2ipf build/bin/book2md: build/libinf.a
build/bin/inf2ipf build/bin/md2ipf build/bin/book2md build/bin/rxipfc build/libinf.a: FORCE
	$(MAKE) -C .. macos/$@
.PHONY: FORCE
FORCE:
clean:
	rm -rf build
check:
	$(MAKE) -C .. check
install: tools
	mkdir -p "$(DESTDIR)$(PREFIX)/bin" "$(DESTDIR)$(PREFIX)/share/rxipfc"
	install -m 755 build/bin/rxipfc build/bin/inf2ipf build/bin/md2ipf build/bin/book2md "$(DESTDIR)$(PREFIX)/bin/"
	cp COPYING AUTHORS README.md "$(DESTDIR)$(PREFIX)/share/rxipfc/"
package: check
	$(MAKE) install DESTDIR="$(CURDIR)/build/stage" PREFIX=/rxipfc
	tar -czf build/rxipfc-macos-$(shell uname -m).tar.gz -C build/stage rxipfc

build/ipfcdump: $(wildcard ipfcdump/*.c) ipfcdump/ipfcdump.h
	mkdir -p build
	/usr/bin/clang -include stdlib.h -include wchar.h '-Dmin(a,b)=((a)<(b)?(a):(b))' -Wno-format ipfcdump/*.c -o $@
SWIFT = MACOSX_DEPLOYMENT_TARGET=13.0 /usr/bin/swiftc -module-cache-path build/modules
VIEWER = crxview
IPFC_DATA = $(wildcard helper/*.nls helper/enti*.txt)
include ../crexx/forge.mk
PAGE_VIEWS = viewer/MarkdownRefresh.swift viewer/MarkdownPage.swift viewer/PageSwipe.swift viewer/Book.swift viewer/Bitmap.swift viewer/PDFPageView.swift viewer/DjVuPage.swift viewer/Page.swift viewer/Thumbnails.swift
VIEWER_FLAGS = -import-objc-header ../crexx/inf.h build/libinf.a $(RUNTIME)
APP = build/$(VIEWER).app/Contents
.PHONY: viewer viewer-check
viewer: build/bin/rxipfc build/libinf.a ../README.ipf viewer/Reader.bmp $(IPFC_DATA)
	mkdir -p "$(APP)/MacOS" "$(APP)/Resources/share/ipfc"
	$(SWIFT) $(VIEWER_FLAGS) -O $(PAGE_VIEWS) viewer/PDFGraphics.swift viewer/Reader.swift -o "$(APP)/MacOS/$(VIEWER)"
	cp viewer/Info.plist "$(APP)/"
	plutil -insert CFBundleDocumentTypes.1 -json '{"CFBundleTypeName":"IBM BookManager","CFBundleTypeRole":"Viewer","CFBundleTypeExtensions":["boo"]}' "$(APP)/Info.plist"
	cp viewer/INFReader.icns viewer/Credits.rtf COPYING AUTHORS "$(APP)/Resources/"
	cp $(IPFC_DATA) "$(APP)/Resources/share/ipfc/"
	build/bin/rxipfc --utf8 ../README.ipf "$(APP)/Resources/README.inf"
	codesign --force --sign - "build/$(VIEWER).app"
	ditto -c -k --keepParent "build/$(VIEWER).app" build/$(VIEWER).zip

BOOKS = build/books/pos*.inf build/books/Sample.inf "$(APP)/Resources/README.inf"
viewer-check: all
	$(SWIFT) $(VIEWER_FLAGS) $(PAGE_VIEWS) test/RawBook.swift test/CheckMarkdown.swift viewer/Check.swift -o build/crexx-read
	mkdir -p build/books
	build/bin/rxipfc viewer/Sample.ipf build/books/Sample.inf
	set -e; export IPFCARTWORK=test/pos IPFCIMBED=test/pos; \
	for i in 1 2 3 4 5 6 7 8 9 10; do \
	    set --; if test "$$i" = 5; then set -- --cp850; fi; \
	    build/bin/rxipfc test/pos/pos$$i.ipf build/books/pos$$i.inf "$$@"; \
	done
	build/crexx-read $(BOOKS) test/Markdown.md ../README.md
	$(MAKE) pdf-check djvu-check

build/compare: viewer/Book.swift viewer/Bitmap.swift test/RawBook.swift test/RoundTrip.swift build/libinf.a
	mkdir -p build/bin
	$(SWIFT) $(VIEWER_FLAGS) -O $(filter %.swift,$^) -o $@

.PHONY: doc-pdf
doc-pdf: doc/S10G-6262-00.pdf

doc/S10G-6262-00.pdf:
	@set -e; temp=$$(mktemp doc/.manual.XXXXXX); trap 'rm -f "$$temp"' EXIT; \
	curl -fLSs '$(shell sed -n 's/^\[guide\]: //p' doc/README.md)' -o "$$temp"; \
	test "$$(head -c 5 "$$temp")" = '%PDF-'; \
	mv "$$temp" "$@"

build/boo-check: viewer/Book.swift viewer/Bitmap.swift test/CheckBookManager.swift build/libinf.a
	$(SWIFT) $(VIEWER_FLAGS) viewer/Book.swift viewer/Bitmap.swift test/CheckBookManager.swift -o $@

.PHONY: pdf-check
pdf-check: build/libinf.a
	python3 ../crexx/pdf_fixture.py build
	$(SWIFT) $(VIEWER_FLAGS) $(PAGE_VIEWS) viewer/PDFGraphics.swift test/CheckPDF.swift -o build/check-pdf
	build/check-pdf build/pages.pdf build/vector.pdf build/xref.pdf doc/Information_Presentation_Facility_Guide_and_Reference_199203.pdf

.PHONY: djvu-check
djvu-check: build/libinf.a
	python3 ../crexx/djvu_fixture.py build
	$(SWIFT) $(VIEWER_FLAGS) $(PAGE_VIEWS) test/CheckDjVu.swift -o build/check-djvu
	build/check-djvu build/single.djv build/bundle.djvu
