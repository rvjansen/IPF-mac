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

all: build/bin/wipfc resources
build/bin/wipfc: $(objects)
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
	mkdir -p build/share/wipfc
	cp helper/*.txt helper/*.nls build/share/wipfc/
check: all build/ipfcdump
	sh test/check.sh
install: all
	mkdir -p "$(DESTDIR)$(PREFIX)/bin" "$(DESTDIR)$(PREFIX)/share/wipfc"
	install -m 755 build/bin/wipfc "$(DESTDIR)$(PREFIX)/bin/"
	cp build/share/wipfc/* COPYING AUTHORS README.md "$(DESTDIR)$(PREFIX)/share/wipfc/"
package: check
	$(MAKE) install DESTDIR="$(CURDIR)/build/stage" PREFIX=/wipfc
	tar -czf build/wipfc-macos-$(shell uname -m).tar.gz -C build/stage wipfc
