#ifndef BYTECODE_H
#define BYTECODE_H

#include "reader.h"
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#define PUB_FLAG_FUNCTION 0
#define PUB_FLAG_GLOBAL 1

// The largest number of global variables of a program (and of a unit): they
// take 8 bytes each and are all initialized when the program starts, so a
// corrupted count must not make the VM allocate gigabytes
#define MAX_GLOBALS ((size_t)1 << 24)

typedef struct {
  const char *name;    // Direct pointer to string
  int32_t code_offset; // Offset into bytecode section (for functions) or global
                       // index
  uint8_t flag;        // PUB_FLAG_FUNCTION or PUB_FLAG_GLOBAL
} public_symbol;

typedef struct {
  // Memory-mapped file
  const uint8_t *map_base;
  size_t map_size;

  int32_t version;

  const char *string_table;
  size_t string_table_size;

  const uint8_t *code;
  size_t code_size;

  const uint8_t *pubs;
  size_t pubs_len;

  const uint8_t *imports;
  size_t imports_len;

  size_t globals_count;

  const char *name; // unit name
  const char *path; // path of the file, for messages
} bytecode;

/*
 * Load a bytecode file and check its header, string table, imports and public
 * symbols (the code is checked when it is decoded). Report a problem on stderr
 * and return NULL if the file is malformed. Takes ownership of fd.
 */
bytecode *bytecode_load_fd(int fd, const char *path);
bytecode *bytecode_load(const char *path);

/*
 * Report a problem with a bytecode file: prints "Error: <path>: <message>".
 */
void bytecode_error(const char *path, const char *fmt, ...)
    __attribute__((format(printf, 2, 3)));

void bytecode_free(bytecode *bc);

typedef struct {
  byte_reader reader;
  const char *string_table;
  size_t string_table_size;
  size_t len;
  size_t curr;
} bytecode_iterator;

size_t bytecode_count_globals(bytecode **bc_arr, size_t n);

void bytecode_pubs_init(bytecode_iterator *iter, const bytecode *bc);
bool bytecode_pubs_next(bytecode_iterator *iter, public_symbol *out);

void bytecode_imports_init(bytecode_iterator *iter, const bytecode *bc);
bool bytecode_imports_next(bytecode_iterator *iter, const char **out_name);
/*
 * Get string from string table by offset
 */
static inline const char *bytecode_get_string(const bytecode *bc,
                                              int32_t offset) {
  if (!bc || offset < 0 || (size_t)offset >= bc->string_table_size) {
    return NULL;
  }
  return bc->string_table + offset;
}

#endif // BYTECODE_H
