CREXX_BIN ?= $(dir $(shell command -v rxforge))
CREXX_SRC ?= $(shell sed -n 's/^CMAKE_HOME_DIRECTORY:INTERNAL=//p' "$(CREXX_BIN)/../CMakeCache.txt")
INCLUDES = -I$(CREXX_BIN)/../generated $(addprefix -I$(CREXX_SRC)/,interpreter interpreter/jit interpreter/rxvmplugin assembler binutils/include rxpa platform third_party/avl_tree third_party/utf8 interpreter/rxvml interpreter/rxvmplugin/rxvmplugins/mc_decimal/decnumber)
RUNTIME = -L$(CREXX_BIN) -lrxstdlib_forge -lrxvml -lrxpashim -lrxvmplugin -lrxvmref -lrxvmmemory -lrxbin -lplatform $(CREXX_BIN)/rxvm_mc_decimal_manual.a -ldecnumber -lavl_tree -lrxpa -framework Network -framework Security -framework CoreFoundation
