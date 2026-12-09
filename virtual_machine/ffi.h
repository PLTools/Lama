#ifndef FFI_CALL_H
#define FFI_CALL_H

#include "../runtime/runtime_common.h"
#include "insn.h"
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef enum { FFI_REGULAR, FFI_ARGS_ARRAY, FFI_VARIADIC } ffi_kind;

typedef struct {
  void *fn_ptr;
  ffi_kind kind;
  int fixed_args;
  // the number of the arguments of the function, as the interface of the
  // runtime (Std.i) gives it; -1 if it gives none (a variadic function)
  int arity;
  // the name of a variadic function, for the failure of a call with fewer
  // arguments than fixed_args; NULL for the others
  const char *variadic_name;
} ffi_resolved;

typedef struct ffi_call_table ffi_call_table;

ffi_call_table *ffi_call_table_create(void);
void ffi_call_table_destroy(ffi_call_table *table);

#define FFI_UNDEFINED ((size_t)-1)

/*
 * Find existing or resolve and add. Returns FFI_UNDEFINED if the runtime does
 * not define the function.
 */
size_t ffi_call_table_intern(ffi_call_table *table, const char *name);

/*
 * Whether the runtime defines the external function name of Lama
 */
bool ffi_function_defined(const char *name);
size_t ffi_call_table_len(ffi_call_table *table);

ffi_resolved *ffi_call_table_release(ffi_call_table *table);

typedef struct {
  ffi_call_table *table;
  size_t curr;
} ffi_call_iterator;

void ffi_call_table_emit_init(ffi_call_iterator *iter, ffi_call_table *table);
bool ffi_call_table_emit_next(ffi_call_iterator *iter, ffi_resolved **out);

intptr_t ffi_call_c(const ffi_resolved *res, intptr_t *args, int n_args);

#endif // FFI_CALL_H
