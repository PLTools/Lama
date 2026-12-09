CC = gcc
CFLAGS = -Wall -Wextra -std=c99 -O3
# the compiler writes the headers that each object includes into a .d file next to it (see the end)
DEPFLAGS = -MMD -MP
LIBS = -lffi -ldl
LDFLAGS = -rdynamic
BUILD_DIR = .vm-build
TARGET = lama.exe
SOURCES = lama.c converter.c vm.c bytecode.c ffi.c loader.c symbols.c ops.c memory.c opcodes.c disasm.c
OBJECTS = $(addprefix $(BUILD_DIR)/,$(SOURCES:.c=.o))

RUNTIME_DIR = ../runtime
RUNTIME_LIB = $(BUILD_DIR)/runtime/runtime.a

all: $(TARGET)

# without optimisation: the handlers of the instructions chain by tail calls with musttail, from a
# loop without it (see ops.h)
debug: CFLAGS += -DDEBUG_PRINT -g3 -O0 -fsanitize=address
debug: $(TARGET)

# the objects and the VM are rebuilt when the compiler or its flags change: after make debug, make
# builds the release VM again, and the other way round
FLAGS_FILE = $(BUILD_DIR)/flags
COMPILE = $(CC) $(CFLAGS) $(LDFLAGS) $(LIBS)

$(FLAGS_FILE): FORCE | $(BUILD_DIR)
	@echo '$(COMPILE)' | cmp -s - $@ || echo '$(COMPILE)' > $@

$(TARGET): $(OBJECTS) $(RUNTIME_LIB) $(FLAGS_FILE) | $(BUILD_DIR)
	$(CC) $(CFLAGS) $(LDFLAGS) -o $@ $(OBJECTS) -Wl,--whole-archive $(RUNTIME_LIB) -Wl,--no-whole-archive $(LIBS)

# the runtime archive is rebuilt whenever a runtime source changes
RUNTIME_SOURCES = $(wildcard $(RUNTIME_DIR)/*.c $(RUNTIME_DIR)/*.h $(RUNTIME_DIR)/*.S) $(RUNTIME_DIR)/Makefile

$(RUNTIME_LIB): $(RUNTIME_SOURCES)
	$(MAKE) -C $(RUNTIME_DIR) LAMA_ENV=0 BUILD_DIR=$(abspath $(BUILD_DIR)/runtime)

$(BUILD_DIR):
	mkdir -p $@

$(BUILD_DIR)/%.o: %.c $(FLAGS_FILE) | $(BUILD_DIR)
	$(CC) $(CFLAGS) $(DEPFLAGS) -c -o $@ $<

# the numbers of the arguments of the functions of the runtime (a table in ffi.c), from its
# interface: a line F,<name>,<number>; gives an entry {"<name>", <number>}, (a variadic function
# has no number there)
$(BUILD_DIR)/std_arities.h: $(RUNTIME_DIR)/Std.i | $(BUILD_DIR)
	sed -n 's/^F,\([A-Za-z0-9_]*\),\([0-9][0-9]*\);$$/{"\1", \2},/p' $< > $@

$(BUILD_DIR)/ffi.o: ffi.c $(BUILD_DIR)/std_arities.h $(FLAGS_FILE) | $(BUILD_DIR)
	$(CC) $(CFLAGS) $(DEPFLAGS) -I$(BUILD_DIR) -c -o $@ $<

clean:
	$(MAKE) -C $(RUNTIME_DIR) BUILD_DIR=$(abspath $(BUILD_DIR)/runtime) clean
	$(RM) -r $(BUILD_DIR) $(TARGET)

.PHONY: all debug clean FORCE

-include $(OBJECTS:.o=.d)
