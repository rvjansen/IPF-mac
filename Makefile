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
CXX = /usr/bin/clang++
CPPFLAGS = -I. -D__UNIX__
CXXFLAGS = -Wno-deprecated-declarations -std=c++14 -O2 -MMD -MP
objects = $(patsubst cpp/%.cpp,build/%.o,$(wildcard cpp/*.cpp))
PREFIX ?= /usr/local

all: build/bin/ipfc build/bin/inf2ipf resources
build/bin/ipfc: $(objects)
	mkdir -p build/bin
	$(CXX) $(objects) -liconv -o $@
build/%.o: cpp/%.cpp
	@mkdir -p build
	$(CXX) $(CPPFLAGS) $(CXXFLAGS) -c $< -o $@
build/ipfcdump: $(wildcard ipfcdump/*.c) ipfcdump/ipfcdump.h
	mkdir -p build
	/usr/bin/clang -include stdlib.h -include wchar.h '-Dmin(a,b)=((a)<(b)?(a):(b))' -Wno-format ipfcdump/*.c -o $@
clean:
	rm -rf build
-include $(objects:.o=.d)

.PHONY: all resources check clean install package
resources:
	mkdir -p build/share/ipfc
	cp helper/*.txt helper/*.nls build/share/ipfc/
check: all build/ipfcdump build/compare
	sh test/check.sh
install: all
	mkdir -p "$(DESTDIR)$(PREFIX)/bin" "$(DESTDIR)$(PREFIX)/share/ipfc"
	install -m 755 build/bin/ipfc build/bin/inf2ipf "$(DESTDIR)$(PREFIX)/bin/"
	cp build/share/ipfc/* COPYING AUTHORS README.md "$(DESTDIR)$(PREFIX)/share/ipfc/"
	mkdir -p "$(DESTDIR)$(PREFIX)/share/ipfc/doc"
	cp doc/README.md doc/SHA256SUMS "$(DESTDIR)$(PREFIX)/share/ipfc/doc/"
package: check
	$(MAKE) install DESTDIR="$(CURDIR)/build/stage" PREFIX=/ipfc
	tar -czf build/ipfc-macos-$(shell uname -m).tar.gz -C build/stage ipfc

SWIFT = MACOSX_DEPLOYMENT_TARGET=13.0 /usr/bin/swiftc -module-cache-path build/modules
APP = build/infviewer.app/Contents
.PHONY: viewer viewer-check
viewer: all
	mkdir -p "$(APP)/MacOS" "$(APP)/Resources"
	$(SWIFT) -O viewer/Book.swift viewer/Bitmap.swift viewer/Recover.swift viewer/Reader.swift -o "$(APP)/MacOS/infviewer"
	cp viewer/Info.plist "$(APP)/"
	cp viewer/INFReader.icns viewer/Credits.rtf COPYING AUTHORS "$(APP)/Resources/"
	build/bin/ipfc -q -i viewer/Sample.ipf "$(APP)/Resources/Sample.inf"
	codesign --force --sign - "build/infviewer.app"
	ditto -c -k --keepParent "build/infviewer.app" build/infviewer.zip

viewer-check: viewer
	$(SWIFT) viewer/Book.swift viewer/Bitmap.swift viewer/Check.swift -o build/read
	mkdir -p build/books
	set -e; export IPFCARTWORK=test/pos IPFCIMBED=test/pos; \
	for i in 1 2 3 4 5 6 7 8 9 10; do \
	    build/bin/ipfc -q -i test/pos/pos$$i.ipf build/books/pos$$i.inf; \
	done
	build/read build/books/pos*.inf "$(APP)/Resources/Sample.inf"

build/bin/inf2ipf: viewer/Book.swift viewer/Bitmap.swift viewer/Recover.swift viewer/Decompile.swift
	mkdir -p build/bin
	$(SWIFT) -O $^ -o $@

build/compare: viewer/Book.swift viewer/Bitmap.swift test/RoundTrip.swift
	mkdir -p build/bin
	$(SWIFT) -O $^ -o $@

.PHONY: doc-pdf
doc-pdf: doc/S10G-6262-00.pdf

doc/S10G-6262-00.pdf:
	@set -e; temp=$$(mktemp doc/.manual.XXXXXX); trap 'rm -f "$$temp"' EXIT; \
	curl -fLSs '$(shell sed -n 's/^\[guide\]: //p' doc/README.md)' -o "$$temp"; \
	test "$$(head -c 5 "$$temp")" = '%PDF-'; \
	mv "$$temp" "$@"
