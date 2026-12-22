#ifndef __LAMA_RUNTIME__
#define __LAMA_RUNTIME__

#include "runtime_common.h"
#include <assert.h>
#include <stdbool.h>
#include <ctype.h>
#include <errno.h>
#include <limits.h>
#include <regex.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#define WORD_SIZE (CHAR_BIT * sizeof(uintptr_t))

_Noreturn void failure (char *s, ...) __attribute__((format(printf, 1, 2)));

// The tag of an S-expression is the address of a C string, the name of its constructor, and two
// S-expressions have the same tag if and only if it is at the same address: the program has one
// string for each name. Every unit of a compiled program that makes or matches an S-expression
// with a constructor C defines the symbol C.tag (a quote in the name is a dollar sign there) that
// holds the name, as a weak and hidden symbol, and the linker keeps one of these definitions (see
// tag_symbol in src/X86_64.ml). The runtime defines cons.tag, the tag of the lists, in the same
// way, so that the lists that it makes are those of the program.
//
// lama_tag gives the tag of a name for the code that is not compiled, the virtual machine: the
// runtime keeps the tags that it has given, starting with that of the lists, and makes a new one
// for a name it has not seen
const char *lama_tag (const char *name);

// whether name can be the name of a tag: it is made of letters, digits, '_' and '\'' (the virtual
// machine checks the tags of the bytecode with it)
bool lama_tag_valid (const char *name);

#endif
