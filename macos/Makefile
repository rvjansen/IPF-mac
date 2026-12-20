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
.PHONY: all clean install package check
all: build/bin/rxipfc build/bin/inf2ipf
build/bin/rxipfc build/libinf.a: FORCE
	$(MAKE) -C .. macos/$@
.PHONY: FORCE
FORCE:
clean:
	rm -rf build
check:
	$(MAKE) -C .. check
install: all
	mkdir -p "$(DESTDIR)$(PREFIX)/bin" "$(DESTDIR)$(PREFIX)/share/rxipfc"
	install -m 755 build/bin/rxipfc build/bin/inf2ipf "$(DESTDIR)$(PREFIX)/bin/"
	cp COPYING AUTHORS README.md "$(DESTDIR)$(PREFIX)/share/rxipfc/"
package: check
	$(MAKE) install DESTDIR="$(CURDIR)/build/stage" PREFIX=/rxipfc
	tar -czf build/rxipfc-macos-$(shell uname -m).tar.gz -C build/stage rxipfc

build/ipfcdump: $(wildcard ipfcdump/*.c) ipfcdump/ipfcdump.h
	mkdir -p build
	/usr/bin/clang -include stdlib.h -include wchar.h '-Dmin(a,b)=((a)<(b)?(a):(b))' -Wno-format ipfcdump/*.c -o $@
SWIFT = MACOSX_DEPLOYMENT_TARGET=13.0 /usr/bin/swiftc -module-cache-path build/modules
VIEWER = infviewer-crexx
SAMPLE_COMPILER = build/bin/rxipfc
include ../crexx/forge.mk
ADAPTER = viewer/Crexx.swift viewer/BookManager.swift
VIEWER_FLAGS = $(ADAPTER) -import-objc-header ../crexx/inf.h build/libinf.a $(RUNTIME)
APP = build/$(VIEWER).app/Contents
.PHONY: viewer viewer-check
viewer: build/bin/rxipfc build/libinf.a
	mkdir -p "$(APP)/MacOS" "$(APP)/Resources"
	$(SWIFT) $(VIEWER_FLAGS) -O viewer/Book.swift viewer/Bitmap.swift viewer/Recover.swift viewer/Reader.swift -o "$(APP)/MacOS/infviewer"
	cp viewer/Info.plist "$(APP)/"
	plutil -insert CFBundleDocumentTypes.1 -json '{"CFBundleTypeName":"IBM BookManager","CFBundleTypeRole":"Viewer","CFBundleTypeExtensions":["boo"]}' "$(APP)/Info.plist"
	cp viewer/INFReader.icns viewer/Credits.rtf COPYING AUTHORS "$(APP)/Resources/"
	$(SAMPLE_COMPILER) viewer/Sample.ipf "$(APP)/Resources/Sample.inf"
	codesign --force --sign - "build/$(VIEWER).app"
	ditto -c -k --keepParent "build/$(VIEWER).app" build/$(VIEWER).zip

BOOKS = build/books/pos*.inf "$(APP)/Resources/Sample.inf"
viewer-check: viewer all
	$(SWIFT) $(VIEWER_FLAGS) viewer/Book.swift viewer/Bitmap.swift viewer/Check.swift -o build/crexx-read
	mkdir -p build/books
	set -e; export IPFCARTWORK=test/pos IPFCIMBED=test/pos; \
	for i in 1 2 3 4 5 6 7 8 9 10; do \
	    set --; if test "$$i" = 5; then set -- --cp850; fi; \
	    build/bin/rxipfc test/pos/pos$$i.ipf build/books/pos$$i.inf "$$@"; \
	done
	build/crexx-read $(BOOKS)

build/bin/inf2ipf: viewer/Book.swift viewer/Bitmap.swift viewer/Recover.swift viewer/Decompile.swift $(ADAPTER) build/libinf.a
	mkdir -p build/bin
	$(SWIFT) $(VIEWER_FLAGS) -O $(filter-out $(ADAPTER) build/libinf.a,$^) -o $@

build/compare: viewer/Book.swift viewer/Bitmap.swift test/RoundTrip.swift $(ADAPTER) build/libinf.a
	mkdir -p build/bin
	$(SWIFT) $(VIEWER_FLAGS) -O $(filter-out $(ADAPTER) build/libinf.a,$^) -o $@

.PHONY: doc-pdf
doc-pdf: doc/S10G-6262-00.pdf

doc/S10G-6262-00.pdf:
	@set -e; temp=$$(mktemp doc/.manual.XXXXXX); trap 'rm -f "$$temp"' EXIT; \
	curl -fLSs '$(shell sed -n 's/^\[guide\]: //p' doc/README.md)' -o "$$temp"; \
	test "$$(head -c 5 "$$temp")" = '%PDF-'; \
	mv "$$temp" "$@"

build/boo-check: viewer/Book.swift viewer/Bitmap.swift test/CheckBookManager.swift viewer/BookManager.swift viewer/Crexx.swift build/libinf.a
	$(SWIFT) $(VIEWER_FLAGS) viewer/Book.swift viewer/Bitmap.swift test/CheckBookManager.swift -o $@
