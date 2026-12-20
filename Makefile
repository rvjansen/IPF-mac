.PHONY: all viewer viewer-check check clean install package doc-pdf crexx-viewer crexx-check
all viewer viewer-check check clean install package doc-pdf:
	$(MAKE) -C macos $@

crexx-viewer crexx-check: macos/build/libinf.a rxipfc
	$(MAKE) -C macos $(if $(filter crexx-check,$@),viewer-check,viewer) CREXX_VIEWER=1

include crexx/forge.mk
macos/build/libinf.a: crexx/reader.crexx crexx/inf.c crexx/inf.h crexx/forge.mk
	mkdir -p macos/build
	cp $< macos/build/reader.crexx
	cd macos/build && rxc reader && rxas reader && rxforge --emit-lib -o libreader.a reader.rxbin
	$(CC) -O2 $(INCLUDES) -c crexx/inf.c -o macos/build/inf.o
	libtool -static -o $@ macos/build/inf.o macos/build/libreader.a

.PHONY: crexx-library
crexx-library: macos/build/libinf.dylib
macos/build/libinf.dylib: macos/build/libinf.a crexx/exports
	$(CC) -dynamiclib -install_name @rpath/libinf.dylib -Wl,-exported_symbols_list,crexx/exports -Wl,-force_load,$< $(RUNTIME) -o $@

.PHONY: crexx-example
crexx-example: macos/build/inf-example
macos/build/inf-example: macos/viewer/Example.swift macos/build/libinf.dylib
	swiftc -module-cache-path macos/build/modules -import-objc-header crexx/inf.h $< macos/build/libinf.dylib -Xlinker -rpath -Xlinker @executable_path -o $@

.PHONY: rxipfc rxipfc-check
rxipfc: macos/build/bin/rxipfc
macos/build/bin/rxipfc: crexx/compiler/rxipfc.crexx Makefile
	mkdir -p macos/build/compiler macos/build/bin
	cp $< macos/build/compiler/
	cd macos/build/compiler && rxc rxipfc && rxas rxipfc
	# Forge the reader-independent compiler and its libraries as one package.
	cd macos/build/compiler && rxforge --no-stdlib -s -o ../bin/rxipfc rxipfc.rxbin \
	    "$(abspath $(CREXX_BIN))/library.rxbin" "$(abspath $(CREXX_BIN))/classlib.rxbin"

rxipfc-check: rxipfc crexx-check
	$(MAKE) -C macos build/compare
	sh crexx/compiler/test/check.sh

.PHONY: rxipfc-benchmark
rxipfc-benchmark: rxipfc
	$(MAKE) -C macos build/bin/ipfc resources
	python3 crexx/compiler/test/benchmark.py
