.PHONY: all viewer viewer-check check clean install package doc-pdf crexx-viewer crexx-check
all viewer viewer-check install package: macos/build/libinf.a rxipfc
	$(MAKE) -C macos $@
clean doc-pdf:
	$(MAKE) -C macos $@
crexx-viewer: viewer
crexx-check: viewer-check
check: rxipfc-check
	$(MAKE) -C macos build/ipfcdump
	cd macos && sh test/check.sh

include crexx/forge.mk
macos/build/libinf.a: crexx/inf_reader.crexx crexx/boo_reader.crexx crexx/inf2ipf.crexx crexx/inf.c crexx/inf.h crexx/forge.mk
	mkdir -p macos/build
	cp crexx/inf_reader.crexx crexx/boo_reader.crexx crexx/inf2ipf.crexx macos/build/
	cd macos/build && rxc inf_reader && rxas inf_reader && rxforge --emit-lib -o libreader.a inf_reader.rxbin
	cd macos/build && rxc boo_reader && rxas boo_reader && rxforge --emit-lib -o libboo.a boo_reader.rxbin
	cd macos/build && rxc inf2ipf && rxas inf2ipf && rxforge --emit-lib -o libexport.a inf2ipf.rxbin
	$(CC) -O2 $(INCLUDES) -c crexx/inf.c -o macos/build/inf.o
	libtool -static -o $@ macos/build/inf.o macos/build/libreader.a macos/build/libboo.a macos/build/libexport.a

.PHONY: inf2ipf
inf2ipf: macos/build/libinf.a
	$(MAKE) -C macos build/bin/inf2ipf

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

rxipfc-check: crexx-check
	$(MAKE) -C macos build/compare
	sh crexx/compiler/test/check.sh

.PHONY: rxipfc-benchmark
rxipfc-benchmark: rxipfc
	python3 crexx/compiler/test/benchmark.py

.PHONY: boo-check
boo-check: macos/build/libinf.a
	@test -n "$(BOO_DIR)" || (echo "Set BOO_DIR to a directory of BookManager books"; exit 1)
	$(MAKE) -C macos build/boo-check
	macos/build/boo-check "$(BOO_DIR)"
