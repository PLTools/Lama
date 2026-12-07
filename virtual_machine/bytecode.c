#define _POSIX_C_SOURCE 200809L
#include "bytecode.h"
#include "memory.h"
#include "opcodes.h"
#include <errno.h>
#include <fcntl.h>
#include <libgen.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

#define MAGIC "LaMa"
#define MAGIC_SIZE 4
#define BYTECODE_VERSION 1
#define HEADER_SIZE (MAGIC_SIZE + 20)
#define PUB_ENTRY_SIZE 9
#define IMPORT_ENTRY_SIZE 4

void bytecode_error(const char *path, const char *fmt, ...) {
  va_list args;
  fprintf(stderr, "Error: %s: ", path);
  va_start(args, fmt);
  vfprintf(stderr, fmt, args);
  va_end(args);
  fputc('\n', stderr);
}

/*
 * The string table must end with a NUL byte, so that every offset into it
 * names a NUL-terminated string within the table.
 */
static bool valid_string_offset(int32_t offset, size_t string_table_size) {
  return offset >= 0 && (size_t)offset < string_table_size;
}

static bool check_imports(const char *path, const bytecode *bc) {
  for (size_t i = 0; i < bc->imports_len; i++) {
    int32_t name = read_i32_le(bc->imports + i * IMPORT_ENTRY_SIZE);
    if (!valid_string_offset(name, bc->string_table_size)) {
      bytecode_error(path,
                     "import #%zu: name offset %d is outside the string table "
                     "(%zu bytes)",
                     i, name, bc->string_table_size);
      return false;
    }
  }
  return true;
}

static bool check_public_symbols(const char *path, const bytecode *bc) {
  for (size_t i = 0; i < bc->pubs_len; i++) {
    const uint8_t *entry = bc->pubs + i * PUB_ENTRY_SIZE;
    int32_t name_offset = read_i32_le(entry);
    int32_t value = read_i32_le(entry + 4);
    uint8_t flag = entry[8];
    if (!valid_string_offset(name_offset, bc->string_table_size)) {
      bytecode_error(path,
                     "public symbol #%zu: name offset %d is outside the string "
                     "table (%zu bytes)",
                     i, name_offset, bc->string_table_size);
      return false;
    }
    const char *name = bc->string_table + name_offset;
    switch (flag) {
    case PUB_FLAG_FUNCTION:
      // that it is the start of a function is checked when the code is decoded
      if (value < 0 || (size_t)value >= bc->code_size) {
        bytecode_error(path,
                       "public function '%s': code offset %d is outside the "
                       "code (%zu bytes)",
                       name, value, bc->code_size);
        return false;
      }
      break;
    case PUB_FLAG_GLOBAL:
      if (value < 0 || (size_t)value >= bc->globals_count) {
        bytecode_error(path,
                       "public global '%s': index %d is out of range [0, %zu)",
                       name, value, bc->globals_count);
        return false;
      }
      break;
    default:
      bytecode_error(path, "public symbol '%s': unknown kind %u", name,
                     (unsigned)flag);
      return false;
    }
  }
  return true;
}

bytecode *bytecode_load_fd(int fd, const char *path) {
  bytecode *bc = NULL;
  const uint8_t *data = MAP_FAILED;
  size_t file_size = 0;
  struct stat st;
  if (fstat(fd, &st) < 0) {
    bytecode_error(path, "%s", strerror(errno));
    goto out;
  }

  file_size = (size_t)st.st_size;

  if (file_size == 0) {
    bytecode_error(path, "empty file");
    goto out;
  }

  data = mmap(NULL, file_size, PROT_READ, MAP_PRIVATE, fd, 0);
  if (data == MAP_FAILED) {
    bytecode_error(path, "cannot map the file: %s", strerror(errno));
    goto out;
  }

  byte_reader reader;
  reader_init(&reader, data, file_size);

  if (file_size < HEADER_SIZE) {
    bytecode_error(path, "the file is too small for the header (%zu bytes)",
                   file_size);
    goto out;
  }

  if (memcmp(data, MAGIC, MAGIC_SIZE) != 0) {
    bytecode_error(path, "not a bytecode file (no magic number)");
    goto out;
  }

  reader_skip(&reader, MAGIC_SIZE);

  int32_t version = reader_i32(&reader);
  int32_t string_table_size = reader_i32(&reader);
  int32_t globals_count = reader_i32(&reader);
  int32_t num_imports = reader_i32(&reader);
  int32_t num_pubs = reader_i32(&reader);

  if (version != BYTECODE_VERSION) {
    bytecode_error(path, "unsupported bytecode version %d (expected %d)",
                   version, BYTECODE_VERSION);
    goto out;
  }

  if (string_table_size < 0 || globals_count < 0 || num_imports < 0 ||
      num_pubs < 0) {
    bytecode_error(path, "negative size in the header");
    goto out;
  }

  if ((size_t)globals_count > MAX_GLOBALS) {
    bytecode_error(path, "too many global variables (%d, at most %zu)",
                   globals_count, MAX_GLOBALS);
    goto out;
  }

  // the sizes are below 2^31, so the sums do not overflow
  size_t st_offset = HEADER_SIZE;
  size_t imports_offset = st_offset + (size_t)string_table_size;
  size_t pubs_offset = imports_offset + (size_t)num_imports * IMPORT_ENTRY_SIZE;
  size_t code_offset = pubs_offset + (size_t)num_pubs * PUB_ENTRY_SIZE;

  if (code_offset > file_size) {
    bytecode_error(path,
                   "the sections exceed the file size (the code would start "
                   "at %zu, the file has %zu bytes)",
                   code_offset, file_size);
    goto out;
  }

  size_t code_size = file_size - code_offset;

  if (code_size == 0 || data[code_offset + code_size - 1] != OP_EOF) {
    bytecode_error(path, "the code does not end with EOF");
    goto out;
  }

  // code offsets are int32
  if (code_size > INT32_MAX) {
    bytecode_error(path, "the code is too large (%zu bytes)", code_size);
    goto out;
  }

  const char *string_table = (const char *)data + st_offset;

  if (string_table_size > 0 && string_table[string_table_size - 1] != '\0') {
    bytecode_error(path, "the string table does not end with a NUL byte");
    goto out;
  }

  bc = ALLOC(bytecode);

  bc->map_base = data;
  bc->map_size = file_size;
  bc->version = version;

  bc->string_table = string_table;
  bc->string_table_size = (size_t)string_table_size;
  bc->code = data + code_offset;
  bc->code_size = code_size;
  bc->globals_count = (size_t)globals_count;

  bc->pubs = data + pubs_offset;
  bc->pubs_len = (size_t)num_pubs;

  bc->imports = data + imports_offset;
  bc->imports_len = (size_t)num_imports;

  // will be set later
  bc->name = NULL;
  bc->path = ESTRDUP(path);

  if (!check_imports(path, bc) || !check_public_symbols(path, bc)) {
    free((void *)bc->path);
    free(bc);
    bc = NULL;
  }

out:
  close(fd);
  if (!bc && data != MAP_FAILED) {
    munmap((void *)data, file_size);
  }
  return bc;
}

bytecode *bytecode_load(const char *path) {
  int fd = open(path, O_RDONLY);
  if (fd < 0) {
    bytecode_error(path, "%s", strerror(errno));
    return NULL;
  }

  return bytecode_load_fd(fd, path);
}

void bytecode_pubs_init(bytecode_iterator *iter, const bytecode *bc) {
  reader_init(&iter->reader, bc->pubs, bc->pubs_len * PUB_ENTRY_SIZE);
  iter->string_table = bc->string_table;
  iter->string_table_size = bc->string_table_size;
  iter->len = bc->pubs_len;
  iter->curr = 0;
}

bool bytecode_pubs_next(bytecode_iterator *iter, public_symbol *out) {
  if (iter->curr >= iter->len) {
    return false;
  }
  int32_t name_offset = reader_i32(&iter->reader);
  if (name_offset < 0 || (size_t)name_offset >= iter->string_table_size) {
    fprintf(stderr, "bytecode_pubs_next: name_offset %d out of range\n",
            name_offset);
    return false;
  }
  out->name = iter->string_table + name_offset;
  out->code_offset = reader_i32(&iter->reader);
  out->flag = reader_u8(&iter->reader);

  iter->curr++;
  return true;
}

void bytecode_imports_init(bytecode_iterator *it, const bytecode *bc) {
  reader_init(&it->reader, bc->imports, bc->imports_len * IMPORT_ENTRY_SIZE);
  it->string_table = bc->string_table;
  it->string_table_size = bc->string_table_size;
  it->len = bc->imports_len;
  it->curr = 0;
}

bool bytecode_imports_next(bytecode_iterator *it, const char **out_name) {
  if (it->curr >= it->len) {
    return false;
  }
  int32_t name_offset = reader_i32(&it->reader);
  if (name_offset < 0 || (size_t)name_offset >= it->string_table_size) {
    fprintf(stderr, "bytecode_imports_next: name_offset %d out of range\n",
            name_offset);
    return false;
  }
  *out_name = it->string_table + name_offset;

  it->curr++;
  return true;
}

size_t bytecode_count_globals(bytecode **bc_arr, size_t n) {
  size_t total = 0;
  for (size_t i = 0; i < n; i++) {
    total += bc_arr[i]->globals_count;
  }
  return total;
}

void bytecode_free(bytecode *bc) {
  if (!bc) {
    return;
  }
  munmap((void *)bc->map_base, bc->map_size);
  free((void *)bc->name);
  free((void *)bc->path);
  free(bc);
}
