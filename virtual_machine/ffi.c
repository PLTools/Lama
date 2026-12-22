/*
 * External function calling for Lama VM.
 * Uses libffi to dynamically call C functions.
 */

#include "ffi.h"
#include "../runtime/runtime_common.h"
#include "da.h"
#include "memory.h"
#include <dlfcn.h>
#include <ffi.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

struct ffi_call_table {
  ffi_resolved *data;
  size_t len;
  size_t cap;

  // Used for dedup
  struct {
    const char **data;
    size_t len;
    size_t cap;
  } names;
};

ffi_call_table *ffi_call_table_create(void) {
  ffi_call_table *table = ALLOC(ffi_call_table);
  da_init(*table);
  da_init(table->names);
  return table;
}

void ffi_call_table_destroy(ffi_call_table *table) {
  if (!table) {
    return;
  }
  for (size_t i = 0; i < table->names.len; i++) {
    free((char *)table->names.data[i]);
  }
  da_free(table->names);
  free(table->data);
  free(table);
}

#define FUNC_PREFIX "L"

typedef struct {
  const char *name;        // raw name as it appears in bytecode
  const char *target_name; // explicit dlsym name, or NULL for default
  bool is_args_array;
  int fixed_args;
} func_metadata;

static const func_metadata func_table[] = {
    // Args array functions
    {"substring", NULL, true, 0},
    {"stringcat", NULL, true, 0},
    {"string", NULL, true, 0},
    {"i__Infix_4343", NULL, true, 0}, // strcat
    {"s__Infix_58", NULL, true, 0},   // : (cons)
    {"clone", NULL, true, 0},

    // Variadic functions with mapping
    {"printf", "Bprintf", false, 1},
    {"fprintf", "Bfprintf", false, 2},
    {"sprintf", "Bsprintf", false, 1},
    {"failure", "Bfailure", false, 1},
    {"assert", "Bassert", false, 2},

    // Sentinel
    {NULL, NULL, false, 0}};

/*
 * The runtime function that implements an external function of Lama: the
 * mapped one, or the name with the prefix (NULL if there is none).
 */
static void *lookup_function(const char *name, const func_metadata *meta) {
  if (meta && meta->target_name) {
    return dlsym(RTLD_DEFAULT, meta->target_name);
  }
  // on the heap: the name comes from the bytecode and may be long
  size_t nlen = strlen(name);
  char *prefixed = EMALLOC(sizeof(FUNC_PREFIX) + nlen);
  memcpy(prefixed, FUNC_PREFIX, sizeof(FUNC_PREFIX) - 1);
  memcpy(prefixed + sizeof(FUNC_PREFIX) - 1, name, nlen + 1);
  void *fn = dlsym(RTLD_DEFAULT, prefixed);
  free(prefixed);
  return fn;
}

/*
 * The numbers of the arguments of the functions of the runtime, by their names,
 * as its interface (Std.i) gives them (not for the variadic ones): the Makefile
 * generates the entries from it
 */
static const struct {
  const char *name;
  int arity;
} arity_table[] = {
#include "std_arities.h"
    {NULL, 0}};

// the index of the entry of the function in arity_table, or -1
static int lookup_arity(const char *name) {
  for (int i = 0; arity_table[i].name != NULL; i++) {
    if (strcmp(name, arity_table[i].name) == 0) {
      return i;
    }
  }
  return -1;
}

static const func_metadata *lookup_metadata(const char *name) {
  for (int i = 0; func_table[i].name != NULL; i++) {
    if (strcmp(name, func_table[i].name) == 0) {
      return &func_table[i];
    }
  }
  return NULL;
}

bool ffi_function_defined(const char *name) {
  return lookup_function(name, lookup_metadata(name)) != NULL;
}

size_t ffi_call_table_intern(ffi_call_table *table, const char *name) {
  for (size_t i = 0; i < table->names.len; i++) {
    if (strcmp(table->names.data[i], name) == 0) {
      return i;
    }
  }

  const func_metadata *meta = lookup_metadata(name);

  ffi_kind kind = FFI_REGULAR;
  int fixed_args = 0;
  if (meta) {
    if (meta->is_args_array) {
      kind = FFI_ARGS_ARRAY;
    } else {
      kind = FFI_VARIADIC;
      fixed_args = meta->fixed_args;
    }
  }

  void *fn = lookup_function(name, meta);
  if (!fn) {
    return FFI_UNDEFINED;
  }

  int entry_index = lookup_arity(name);
  ffi_resolved entry = {
      .fn_ptr = fn,
      .kind = kind,
      .fixed_args = fixed_args,
      .arity = entry_index >= 0 ? arity_table[entry_index].arity : -1,
      // that of arity_table or of func_table, which live as long as the program
      .name = entry_index >= 0       ? arity_table[entry_index].name
              : kind == FFI_VARIADIC ? meta->name
                                     : NULL,
  };

  da_append(*table, entry);
  da_append(table->names, ESTRDUP(name));
  return table->len - 1;
}

size_t ffi_call_table_len(ffi_call_table *table) { return table->len; }

const ffi_resolved *ffi_call_table_get(const ffi_call_table *table,
                                       size_t idx) {
  return &table->data[idx];
}

const char *ffi_source_name(const char *name, char *buf, size_t size) {
  static const char *const prefixes[] = {"s__Infix_", "i__Infix_"};
  for (size_t p = 0; p < sizeof(prefixes) / sizeof(prefixes[0]); p++) {
    size_t n = strlen(prefixes[p]);
    if (strncmp(name, prefixes[p], n) != 0) {
      continue;
    }
    // the decimal codes of the characters, one after another: those from 100
    // have 3 digits, the others 2 (the characters of an infix operator are
    // from 33)
    size_t len = (size_t)snprintf(buf, size, "infix ");
    for (const char *c = name + n; *c != '\0' && len + 1 < size;) {
      int digits = *c == '1' ? 3 : 2, code = 0;
      for (int i = 0; i < digits && *c >= '0' && *c <= '9'; i++, c++) {
        code = code * 10 + (*c - '0');
      }
      buf[len++] = (char)code;
    }
    buf[len < size ? len : size - 1] = '\0';
    return buf;
  }
  return name;
}

ffi_resolved *ffi_call_table_release(ffi_call_table *table) {
  ffi_resolved *data = table->data;
  table->data = NULL;
  table->len = 0;
  table->cap = 0;
  return data;
}

void ffi_call_table_emit_init(ffi_call_iterator *iter, ffi_call_table *table) {
  iter->table = table;
  iter->curr = 0;
}

bool ffi_call_table_emit_next(ffi_call_iterator *iter, ffi_resolved **out) {
  if (iter->curr >= iter->table->len) {
    return false;
  }
  *out = &iter->table->data[iter->curr];
  iter->curr++;
  return true;
}

static intptr_t call_args_array(void *fn_ptr, intptr_t *args) {
  ffi_cif cif;
  ffi_type *arg_types[1] = {&ffi_type_pointer};
  void *arg_values[1] = {&args};
  void *result = NULL;

  ffi_status status =
      ffi_prep_cif(&cif, FFI_DEFAULT_ABI, 1, &ffi_type_pointer, arg_types);
  if (status != FFI_OK) {
    fprintf(stderr, "FFI prep failed: status=%d\n", status);
    exit(EXIT_FAILURE);
  }

  ffi_call(&cif, FFI_FN(fn_ptr), &result, arg_values);
  return (intptr_t)result;
}

static intptr_t call_variadic(void *fn_ptr, int fixed_args, intptr_t *args,
                          int n_args) {
  if (n_args < fixed_args) {
    fprintf(stderr, "FFI variadic call: expected at least %d args, got %d\n",
            fixed_args, n_args);
    exit(EXIT_FAILURE);
  }

  ffi_cif cif;
  ffi_type *arg_types[n_args];
  void *arg_values[n_args];
  intptr_t int_values[n_args];
  void *result = NULL;

  // only the variadic tail is unboxed, as in the native wrappers (runtime/printf.S)
  for (int i = 0; i < n_args; i++) {
    if (i >= fixed_args && UNBOXED(args[i])) {
      int_values[i] = UNBOX(args[i]);
      arg_types[i] = &ffi_type_pointer;
      arg_values[i] = &int_values[i];
    } else {
      arg_types[i] = &ffi_type_pointer;
      arg_values[i] = &args[i];
    }
  }

  ffi_status status = ffi_prep_cif_var(&cif, FFI_DEFAULT_ABI, fixed_args,
                                       n_args, &ffi_type_pointer, arg_types);
  if (status != FFI_OK) {
    fprintf(stderr, "FFI prep failed: status=%d\n", status);
    exit(EXIT_FAILURE);
  }

  ffi_call(&cif, FFI_FN(fn_ptr), &result, arg_values);
  return (intptr_t)result;
}

static intptr_t call_regular(void *fn_ptr, intptr_t *args, int n_args) {
  ffi_cif cif;
  // a variable length array of no elements is undefined behaviour, and a function may take no
  // arguments (time, read)
  ffi_type *arg_types[n_args > 0 ? n_args : 1];
  void *arg_values[n_args > 0 ? n_args : 1];
  intptr_t result;

  for (int i = 0; i < n_args; i++) {
    arg_types[i] = &ffi_type_pointer;
    arg_values[i] = &args[i];
  }

  ffi_status status =
      ffi_prep_cif(&cif, FFI_DEFAULT_ABI, n_args, &ffi_type_pointer, arg_types);
  if (status != FFI_OK) {
    fprintf(stderr, "FFI prep failed: status=%d\n", status);
    exit(EXIT_FAILURE);
  }

  ffi_call(&cif, FFI_FN(fn_ptr), &result, arg_values);
  return result;
}

intptr_t ffi_call_c(const ffi_resolved *res, intptr_t *args, int n_args) {
  switch (res->kind) {
  case FFI_ARGS_ARRAY:
    return call_args_array(res->fn_ptr, args);
  case FFI_VARIADIC:
    return call_variadic(res->fn_ptr, res->fixed_args, args, n_args);
  case FFI_REGULAR:
    return call_regular(res->fn_ptr, args, n_args);
  default:
    fprintf(stderr, "Unknown FFI kind: %d\n", res->kind);
    exit(EXIT_FAILURE);
  }
}
