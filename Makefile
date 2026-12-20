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
include crexx/engine.mk

.PHONY: crexx-library
crexx-library: macos/build/libinf.dylib
macos/build/libinf.dylib: macos/build/libinf.a crexx/exports
	$(CC) -dynamiclib -install_name @rpath/libinf.dylib -Wl,-exported_symbols_list,crexx/exports -Wl,-force_load,$< $(RUNTIME) -o $@

.PHONY: crexx-example
crexx-example: macos/build/inf-example
macos/build/inf-example: macos/viewer/Example.swift macos/build/libinf.dylib
	swiftc -module-cache-path macos/build/modules -import-objc-header crexx/inf.h $< macos/build/libinf.dylib -Xlinker -rpath -Xlinker @executable_path -o $@

.PHONY: rxipfc rxipfc-check
rxipfc: $(BUILD)/bin/rxipfc
$(BUILD)/bin/rxipfc: crexx/compiler/rxipfc.crexx Makefile
	mkdir -p $(BUILD)/compiler $(BUILD)/bin
	cp $< $(BUILD)/compiler/
	cd $(BUILD)/compiler && rxc rxipfc && rxas rxipfc
	# Forge the reader-independent compiler and its libraries as one package.
	cd $(BUILD)/compiler && rxforge --no-stdlib -s -o ../bin/rxipfc rxipfc.rxbin \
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
