# Included from the repository root. No Swift compiler is needed here.
BUILD ?= macos/build
MODULES = inf_reader markdown_reader boo_reader inf_layout boo_layout djvu_reader pdf_reader bitmap inf2ipf md2ipf markdown
PACKAGES = $(addprefix $(BUILD)/lib,$(addsuffix .a,$(MODULES)))
$(BUILD)/libboo_layout.a: EXTRA_MODULES = "$(abspath $(CREXX_BIN))/classlib.rxbin"
$(BUILD)/libboo_layout.a: $(CREXX_BIN)/classlib.rxbin
$(PACKAGES): $(BUILD)/lib%.a: crexx/%.crexx
	mkdir -p $(BUILD)
	cp $< $(BUILD)/
	cd $(BUILD) && rxc $* && rxas $* && rxforge --emit-lib -o lib$*.a $*.rxbin $(EXTRA_MODULES)

$(BUILD)/inf.o: crexx/inf.c crexx/inf.h crexx/project.h crexx/forge.mk crexx/engine.mk
	mkdir -p $(BUILD)
	$(CC) -O2 -fPIC $(INCLUDES) -c $< -o $@

$(BUILD)/project.o: crexx/project.c crexx/project.h crexx/inf.h
	mkdir -p $(BUILD)
	$(CC) -O2 -fPIC -c $< -o $@

$(BUILD)/libinf.a: $(BUILD)/inf.o $(BUILD)/project.o $(PACKAGES)
ifeq ($(shell uname -s),Darwin)
	libtool -static -o $@ $^
else
	(printf 'CREATE $@\nADDMOD $<\nADDMOD $(BUILD)/project.o\n'; for lib in $(PACKAGES); do echo "ADDLIB $$lib"; done; printf 'SAVE\nEND\n') | $(AR) -M
endif

$(BUILD)/bin/inf2ipf: crexx/cli.c $(BUILD)/libinf.a
	mkdir -p $(BUILD)/bin
	$(CC) -O2 $^ $(RUNTIME) -o $@

$(BUILD)/bin/md2ipf: crexx/cli.c $(BUILD)/libinf.a
	mkdir -p $(BUILD)/bin
	$(CC) -O2 -DMD2IPF $^ $(RUNTIME) -o $@

ifeq ($(shell uname -s),Darwin)
MD_NATIVE = macos/pdf_text.m
MD_FLAGS = -fobjc-arc -framework PDFKit -framework Foundation
endif
$(BUILD)/bin/book2md: crexx/book2md.c $(MD_NATIVE) $(BUILD)/libinf.a
	mkdir -p $(BUILD)/bin
	$(CC) -O2 $(MD_FLAGS) $^ $(RUNTIME) -o $@

.PHONY: inf2ipf md2ipf engine book2md
md2ipf: $(BUILD)/bin/md2ipf
book2md: $(BUILD)/bin/book2md
inf2ipf: $(BUILD)/bin/inf2ipf
engine: inf2ipf md2ipf book2md rxipfc

$(BUILD)/engine-test: crexx/check.c $(BUILD)/libinf.a
	$(CC) -O2 $^ $(RUNTIME) -o $@

.PHONY: engine-check
engine-check: engine $(BUILD)/engine-test
	python3 crexx/pdf_fixture.py $(BUILD)
	python3 crexx/djvu_fixture.py $(BUILD)
	$(BUILD)/engine-test $(BUILD)/pages.pdf $(BUILD)/cycle.pdf $(BUILD)/encrypted.pdf $(BUILD)/vector.pdf $(BUILD)/single.djv $(BUILD)/bundle.djvu $(BUILD)/truncated.djvu
	python3 crexx/test_export.py $(BUILD)/bin
	python3 crexx/test_markdown.py $(BUILD)/bin
	python3 crexx/test_bookmanager.py $(BUILD)/bin
