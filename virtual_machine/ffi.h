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
  // the name of the function in the interface of the runtime, for the failure
  // of a call of a closure with a wrong number of arguments (see
  // ffi_source_name); NULL for a function that the interface does not give
  // and that is not variadic, which is not checked
  const char *name;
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

/*
 * The entry number idx of the table, as ffi_call_table_intern returns it
 */
const ffi_resolved *ffi_call_table_get(const ffi_call_table *table, size_t idx);

ffi_resolved *ffi_call_table_release(ffi_call_table *table);

typedef struct {
  ffi_call_table *table;
  size_t curr;
} ffi_call_iterator;

void ffi_call_table_emit_init(ffi_call_iterator *iter, ffi_call_table *table);
bool ffi_call_table_emit_next(ffi_call_iterator *iter, ffi_resolved **out);

intptr_t ffi_call_c(const ffi_resolved *res, intptr_t *args, int n_args);

/*
 * The name of the function name of the runtime as the source names it, which
 * the messages give, as the compiler does: an infix operator, whose name is
 * made of the codes of its characters (s__Infix_43), is "infix +". Written into
 * buf, of the given size, which it returns
 */
const char *ffi_source_name(const char *name, char *buf, size_t size);

#endif // FFI_CALL_H
