#include "ops.h"
#include "../runtime/runtime_common.h"
#include "debug.h"
#include "ffi.h"
#include "insn.h"
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

extern uintptr_t __gc_stack_top;

uintptr_t vm_stack_limit;

/*
 * External runtime functions (runtime.c)
 */
extern intptr_t Ls__Infix_43(intptr_t p, intptr_t q);   // +
extern intptr_t Ls__Infix_45(intptr_t p, intptr_t q);   // -
extern intptr_t Ls__Infix_42(intptr_t p, intptr_t q);   // *
extern intptr_t Ls__Infix_47(intptr_t p, intptr_t q);   // /
extern intptr_t Ls__Infix_37(intptr_t p, intptr_t q);   // %
extern intptr_t Ls__Infix_60(intptr_t p, intptr_t q);   // <
extern intptr_t Ls__Infix_6061(intptr_t p, intptr_t q); // <=
extern intptr_t Ls__Infix_62(intptr_t p, intptr_t q);   // >
extern intptr_t Ls__Infix_6261(intptr_t p, intptr_t q); // >=
extern intptr_t Ls__Infix_6161(intptr_t p, intptr_t q); // ==
extern intptr_t Ls__Infix_3361(intptr_t p, intptr_t q); // !=
extern intptr_t Ls__Infix_3838(intptr_t p, intptr_t q); // &&
extern intptr_t Ls__Infix_3333(intptr_t p, intptr_t q); // ||

extern void *Barray(intptr_t *args, intptr_t bn);
extern void *Bsexp(intptr_t *args, intptr_t bn);
extern void *Bclosure(intptr_t *args, intptr_t bn);
extern void *Bstring(intptr_t *args);
extern void *Belem(void *p, intptr_t i);
extern void *Bsta(void *x, intptr_t i, void *v);

extern intptr_t Btag(void *d, intptr_t t, intptr_t n);
extern intptr_t Barray_patt(intptr_t d, intptr_t n);
extern intptr_t Bstring_patt(intptr_t x, intptr_t y);
extern intptr_t Bclosure_tag_patt(intptr_t x);
extern intptr_t Bboxed_patt(intptr_t x);
extern intptr_t Bunboxed_patt(intptr_t x);
extern intptr_t Barray_tag_patt(intptr_t x);
extern intptr_t Bstring_tag_patt(intptr_t x);
extern intptr_t Bsexp_tag_patt(intptr_t x);
extern void Bmatch_failure(intptr_t v, const char *fname, intptr_t line, intptr_t col);
extern void Bcall_failure(intptr_t v) __attribute__((noreturn));
extern void failure(char *s, ...) __attribute__((noreturn, format(printf, 1, 2)));
extern bool is_valid_heap_pointer(const uintptr_t *p);

// Run the instruction at ip (see the dispatch in ops.h)
#ifdef VM_LOOP_DISPATCH
vm_registers vm_loop_state;

#define DISPATCH_JUMP()                                                        \
  do {                                                                         \
    vm_loop_state = (vm_registers){STATE};                                     \
    return;                                                                    \
  } while (0)
#else
#define DISPATCH_JUMP()                                                        \
  do {                                                                         \
    MUSTTAIL return ip->func(STATE);                                           \
  } while (0)
#endif

// Run the next instruction
#define DISPATCH()                                                             \
  do {                                                                         \
    ip++;                                                                      \
    DISPATCH_JUMP();                                                           \
  } while (0)

/*
 * Stack manipulation macros (stack grows downwards)
 */
#define STACK_PUSH(sp, val) (*--(sp) = (val))
#define STACK_POP(sp) (*sp++)
#define STACK_PEEK(sp) (*sp)
#define SYNC_GC_STACK(sp) (__gc_stack_top = (uintptr_t)((sp) - 1))
#define STACK_REVERSE(base, n)                                                 \
  do {                                                                         \
    for (int32_t _i = 0; _i < (n) / 2; _i++) {                                 \
      intptr_t _tmp = (base)[_i];                                                  \
      (base)[_i] = (base)[(n) - 1 - _i];                                       \
      (base)[(n) - 1 - _i] = _tmp;                                             \
    }                                                                          \
  } while (0)

#define FRAME_SAVED_BP (-1)
#define FRAME_SAVED_IP (-2)
#define FRAME_SAVED_SP (-3)
#define FRAME_LOCALS (-4)

#define PUSH_FRAME(n_args_val, saved_bp, saved_ip, caller_sp_val)              \
  do {                                                                         \
    STACK_PUSH(sp, n_args_val);                                                \
    intptr_t *new_bp = sp;                                                         \
    STACK_PUSH(sp, (intptr_t)(saved_bp));                                          \
    STACK_PUSH(sp, (intptr_t)(saved_ip));                                          \
    STACK_PUSH(sp, (intptr_t)(caller_sp_val));                                     \
    bp = new_bp;                                                               \
  } while (0)

#define DEFINE_BINARY_OP(name, fn, opname)                                     \
  void name(DECL_STATE) {                                                      \
    intptr_t y = STACK_POP(sp);                                                    \
    intptr_t x = STACK_POP(sp);                                                    \
    VM_DEBUG(opname ": x=0x%lx, y=0x%lx\n", (unsigned long)x,                  \
             (unsigned long)y);                                                \
    intptr_t res = fn(x, y);                                                       \
    VM_DEBUG(opname " result=%ld\n", (long)UNBOX(res));                        \
    STACK_PUSH(sp, res);                                                       \
    DISPATCH();                                                                \
  }

#define DEFINE_UNARY_OP(name, fn, opname)                                      \
  void name(DECL_STATE) {                                                      \
    intptr_t val = STACK_POP(sp);                                                  \
    VM_DEBUG(opname ": val=0x%lx\n", (unsigned long)val);                      \
    intptr_t result = fn(val);                                                     \
    VM_DEBUG(opname " result=%ld\n", (long)UNBOX(result));                     \
    STACK_PUSH(sp, result);                                                    \
    DISPATCH();                                                                \
  }

DEFINE_BINARY_OP(op_add, Ls__Infix_43, "ADD")
DEFINE_BINARY_OP(op_sub, Ls__Infix_45, "SUB")
DEFINE_BINARY_OP(op_mul, Ls__Infix_42, "MUL")
DEFINE_BINARY_OP(op_div, Ls__Infix_47, "DIV")
DEFINE_BINARY_OP(op_mod, Ls__Infix_37, "MOD")
DEFINE_BINARY_OP(op_lt, Ls__Infix_60, "LT")
DEFINE_BINARY_OP(op_le, Ls__Infix_6061, "LE")
DEFINE_BINARY_OP(op_gt, Ls__Infix_62, "GT")
DEFINE_BINARY_OP(op_ge, Ls__Infix_6261, "GE")
DEFINE_BINARY_OP(op_eq, Ls__Infix_6161, "EQ")
DEFINE_BINARY_OP(op_ne, Ls__Infix_3361, "NE")
DEFINE_BINARY_OP(op_and, Ls__Infix_3838, "AND")
DEFINE_BINARY_OP(op_or, Ls__Infix_3333, "OR")

/*
 * Pattern matching operations
 */
DEFINE_BINARY_OP(op_patt_str_cmp, Bstring_patt, "PATT_STR_CMP")
DEFINE_UNARY_OP(op_patt_string, Bstring_tag_patt, "PATT_STRING")
DEFINE_UNARY_OP(op_patt_array, Barray_tag_patt, "PATT_ARRAY")
DEFINE_UNARY_OP(op_patt_sexp, Bsexp_tag_patt, "PATT_SEXP")
DEFINE_UNARY_OP(op_patt_boxed, Bboxed_patt, "PATT_BOXED")
DEFINE_UNARY_OP(op_patt_unboxed, Bunboxed_patt, "PATT_UNBOXED")
DEFINE_UNARY_OP(op_patt_closure, Bclosure_tag_patt, "PATT_CLOSURE")

#undef DEFINE_BINARY_OP
#undef DEFINE_UNARY_OP

void op_const(DECL_STATE) {
  ip++;
  intptr_t val = ip->anum;
  VM_DEBUG("CONST: %ld\n", (long)val);
  STACK_PUSH(sp, BOX(val));
  DISPATCH();
}

void op_drop(DECL_STATE) {
  VM_DEBUG("DROP\n");
  (void)STACK_POP(sp);
  DISPATCH();
}

void op_dup(DECL_STATE) {
  intptr_t val = STACK_PEEK(sp);
  VM_DEBUG("DUP: %ld\n", (long)UNBOX(val));
  STACK_PUSH(sp, val);
  DISPATCH();
}

void op_swap(DECL_STATE) {
  intptr_t a = STACK_POP(sp);
  intptr_t b = STACK_POP(sp);
  VM_DEBUG("SWAP: a=%ld, b=%ld\n", (long)UNBOX(a), (long)UNBOX(b));
  STACK_PUSH(sp, a);
  STACK_PUSH(sp, b);
  DISPATCH();
}

void op_elem(DECL_STATE) {
  intptr_t idx = STACK_POP(sp);
  intptr_t arr = STACK_POP(sp);
  VM_DEBUG("ELEM: arr=%p, idx=%ld\n", (void *)arr, (long)UNBOX(idx));
  void *elem = Belem((void *)arr, idx);
  STACK_PUSH(sp, (intptr_t)elem);
  DISPATCH();
}

void op_sta(DECL_STATE) {
  intptr_t val = STACK_POP(sp);
  intptr_t idx = STACK_POP(sp);
  intptr_t arr = STACK_POP(sp);
  VM_DEBUG("STA: arr=%p, idx=%ld, val=%ld\n", (void *)arr, (long)UNBOX(idx),
           (long)UNBOX(val));
  Bsta((void *)arr, idx, (void *)val);
  STACK_PUSH(sp, val);
  DISPATCH();
}

/*
 * Jumps
 */
void op_jmp(DECL_STATE) {
  ip++;
  VM_DEBUG("JMP: target=%p\n", (void *)ip->target);
  ip = ip->target;
  DISPATCH_JUMP();
}

void op_cjmp_z(DECL_STATE) {
  ip++;
  insn *target = ip->target;
  ip++;
  intptr_t val = STACK_POP(sp);
  VM_DEBUG("CJMP_Z: val=%ld, target=%p, will_jump=%d\n", (long)UNBOX(val),
           (void *)target, UNBOX(val) == 0);
  if (UNBOX(val) == 0) {
    ip = target;
  }
  DISPATCH_JUMP();
}

void op_cjmp_nz(DECL_STATE) {
  ip++;
  insn *target = ip->target;
  ip++;
  intptr_t val = STACK_POP(sp);
  VM_DEBUG("CJMP_NZ: val=%ld, target=%p, will_jump=%d\n", (long)UNBOX(val),
           (void *)target, UNBOX(val) != 0);
  if (UNBOX(val) != 0) {
    ip = target;
  }
  DISPATCH_JUMP();
}

/*
 * String, data etc.
 */
void op_string(DECL_STATE) {
  ip++;
  SYNC_GC_STACK(sp);
  // the operand is passed by its address in the instruction stream: passing the address of a local
  // would keep the compiler from turning DISPATCH into a jump
  void *result = Bstring((intptr_t *)&ip->str);
  VM_DEBUG("STRING literal: \"%s\" -> %p\n", ip->str, result);
  STACK_PUSH(sp, (intptr_t)result);
  DISPATCH();
}

void op_barray(DECL_STATE) {
  ip++;
  int32_t n = ip->num;
  VM_DEBUG("BARRAY: n=%d\n", n);
  intptr_t *args = sp;
  STACK_REVERSE(args, n);
  SYNC_GC_STACK(sp);
  void *arr = Barray(args, BOX(n));
  sp = args + n;
  STACK_PUSH(sp, (intptr_t)arr);
  DISPATCH();
}

void op_sexp(DECL_STATE) {
  ip++;
  // the tag, the address of the name of the constructor (see lama_tag in the runtime)
  intptr_t tag = ip->anum;
  ip++;
  int32_t n_fields = ip->num;

  VM_DEBUG("SEXP: tag=%s, n_fields=%d\n", (const char *)tag, n_fields);
  // Use the free slot below the current top for the tag.
  intptr_t *args = sp - 1;
  args[0] = tag;
  STACK_REVERSE(args, n_fields + 1);

  SYNC_GC_STACK(args);
  void *s = Bsexp(args, BOX(n_fields + 1));
  sp += n_fields;
  STACK_PUSH(sp, (intptr_t)s);
  DISPATCH();
}

void op_tag(DECL_STATE) {
  ip++;
  intptr_t tag = ip->anum;
  ip++;
  int32_t n_fields = ip->num;

  intptr_t val = STACK_POP(sp);
  VM_DEBUG("TAG: tag=%s n_fields=%d val=0x%lx\n", (const char *)tag, n_fields,
           (long)val);
  intptr_t result = Btag((void *)val, tag, BOX(n_fields));
  VM_DEBUG("TAG: result=%ld\n", (long)UNBOX(result));
  STACK_PUSH(sp, result);
  DISPATCH();
}

void op_array(DECL_STATE) {
  ip++;
  int32_t n = ip->num;
  intptr_t val = STACK_POP(sp);
  VM_DEBUG("ARRAY: n=%d, val=%p\n", n, (void *)val);
  intptr_t result = Barray_patt(val, BOX(n));
  STACK_PUSH(sp, result);
  DISPATCH();
}

void op_fail(DECL_STATE) {
  (void)bp;
  ip++;
  int32_t line = ip->num;
  ip++;
  int32_t col = ip->num;
  ip++;
  bool drop_value = ip->num;
  ip++;
  const char *module_name = ip->str;

  intptr_t val = drop_value ? STACK_POP(sp) : STACK_PEEK(sp);
  // the source of the unit, as in the other targets
  char source[strlen(module_name) + sizeof(".lama")];
  snprintf(source, sizeof(source), "%s.lama", module_name);
  Bmatch_failure(val, source, BOX(line), BOX(col));
}

/*
 * Load / store global variables (by pointer)
 */
void op_ld_glo(DECL_STATE) {
  ip++;
  intptr_t *ptr = ip->global_ptr;
  VM_DEBUG("LD_GLO ptr=%p val=%ld\n", (void *)ptr, (long)*ptr);
  STACK_PUSH(sp, *ptr);
  DISPATCH();
}

void op_st_glo(DECL_STATE) {
  ip++;
  intptr_t *ptr = ip->global_ptr;
  intptr_t val = STACK_PEEK(sp);
  VM_DEBUG("ST_GLO ptr=%p val=%ld\n", (void *)ptr, (long)val);
  *ptr = val;
  DISPATCH();
}

void op_ld_loc(DECL_STATE) {
  ip++;
  int32_t idx = ip->num;
  VM_DEBUG("LD_LOC[%d] bp=%p val=%ld\n", idx, (void *)bp,
           (long)bp[FRAME_LOCALS - idx]);
  STACK_PUSH(sp, bp[FRAME_LOCALS - idx]);
  DISPATCH();
}

void op_st_loc(DECL_STATE) {
  ip++;
  int32_t idx = ip->num;
  intptr_t val = STACK_PEEK(sp);
  VM_DEBUG("ST_LOC[%d] = %ld bp=%p\n", idx, (long)val, (void *)bp);
  bp[FRAME_LOCALS - idx] = val;
  DISPATCH();
}

void op_ld_arg(DECL_STATE) {
  ip++;
  int32_t idx = ip->num;
  int32_t n_args = (int32_t)bp[0];
  intptr_t val = bp[n_args - idx];
  VM_DEBUG("LD_ARG[%d] n_args=%d bp=%p val=%ld\n", idx, n_args, (void *)bp,
           (long)val);
  STACK_PUSH(sp, val);
  DISPATCH();
}

void op_st_arg(DECL_STATE) {
  ip++;
  int32_t idx = ip->num;
  int32_t n_args = (int32_t)bp[0];
  intptr_t val = STACK_PEEK(sp);
  VM_DEBUG("ST_ARG[%d] = %ld bp=%p\n", idx, (long)val, (void *)bp);
  bp[n_args - idx] = val;
  DISPATCH();
}

void op_ld_clo(DECL_STATE) {
  ip++;
  int32_t idx = ip->num;
  int32_t n_args = (int32_t)bp[0];
  intptr_t *closure = (intptr_t *)bp[n_args + 1];
  VM_DEBUG("LD_CLO[%d] closure=%p val=%ld\n", idx, (void *)closure,
           (long)closure[idx + 1]);
  STACK_PUSH(sp, closure[idx + 1]);
  DISPATCH();
}

void op_st_clo(DECL_STATE) {
  ip++;
  int32_t idx = ip->num;
  int32_t n_args = (int32_t)bp[0];
  intptr_t val = STACK_PEEK(sp);
  intptr_t *closure = (intptr_t *)bp[n_args + 1];
  VM_DEBUG("ST_CLO[%d] = %ld closure=%p\n", idx, (long)val, (void *)closure);
  closure[idx + 1] = val;
  DISPATCH();
}

/*
 * Function call operations
 *
 * frame_size is the most that the function takes of the stack below sp, in
 * bytes (see the decoder): its locals, its operand stack and the frame of a
 * function that it calls. A single comparison checks that it fits.
 */
#define DEFINE_BEGIN(name)                                                     \
  void name(DECL_STATE) {                                                      \
    ip++;                                                                      \
    int32_t n_args = ip->num;                                                  \
    ip++;                                                                      \
    int32_t n_locals = ip->num;                                                \
    ip++;                                                                      \
    uintptr_t frame_size = (uintptr_t)ip->anum;                                \
                                                                               \
    VM_DEBUG("BEGIN n_args=%d n_locals=%d frame_size=%zu bp=%p sp=%p\n",       \
             n_args, n_locals, (size_t)frame_size, (void *)bp, (void *)sp);    \
                                                                               \
    if (__builtin_expect((uintptr_t)sp - vm_stack_limit < frame_size, 0)) {    \
      failure("stack overflow\n");                                             \
    }                                                                          \
                                                                               \
    /* the number of the arguments, which CALL or CALLC put in the frame */    \
    if (bp[0] != n_args) {                                                     \
      failure("Function called with incorrect arguments count. Expected: %d. " \
              "Actual: %" PRIdPTR "\n",                                        \
              n_args, bp[0]);                                                  \
    }                                                                          \
                                                                               \
    for (int32_t i = 0; i < n_locals; i++) {                                   \
      STACK_PUSH(sp, BOX(0));                                                  \
    }                                                                          \
                                                                               \
    DISPATCH();                                                                \
  }

/*
 * The distinction is made at the opcode level to allow for easier validation
 * during decoding (and maybe for future things).
 */
DEFINE_BEGIN(op_begin)
DEFINE_BEGIN(op_begin_closure)
#undef DEFINE_BEGIN

void op_call(DECL_STATE) {
  ip++;
  insn *target = ip->target;
  ip++;
  int32_t n_args = ip->num;
  ip++; // sort of a return address

  VM_DEBUG("CALL target=%p n_args=%d sp=%p bp=%p\n", (void *)target, n_args,
           (void *)sp, (void *)bp);

  intptr_t *caller_sp = sp + n_args;
  PUSH_FRAME(n_args, bp, ip, caller_sp);
  ip = target;
  DISPATCH_JUMP();
}

void op_callc(DECL_STATE) {
  ip++;
  int32_t n_args = ip->num;
  ip++; // sort of a return address

  intptr_t closure_val = *(sp + n_args);
  // the callee must be a closure (a builtin too: its code is a stub that calls the C function)
  if (!is_valid_heap_pointer((uintptr_t *)closure_val) ||
      TAG(TO_DATA(closure_val)->data_header) != CLOSURE_TAG) {
    Bcall_failure(closure_val);
  }
  intptr_t *closure = (intptr_t *)closure_val;
  intptr_t entry = closure[0];
  insn *target = (insn *)entry;

  VM_DEBUG("CALLC closure=%p target=%p n_args=%d sp=%p bp=%p\n",
           (void *)closure, (void *)target, n_args, (void *)sp, (void *)bp);

  intptr_t *caller_sp = sp + n_args + 1;
  PUSH_FRAME(n_args, bp, ip, caller_sp);
  ip = target;
  DISPATCH_JUMP();
}

void op_end(DECL_STATE) {
  intptr_t ret_val = STACK_POP(sp);

  VM_DEBUG("END ret_val=%ld bp=%p sp=%p\n", (long)ret_val, (void *)bp,
           (void *)sp);

  // Restore caller's state from frame
  sp = (intptr_t *)bp[FRAME_SAVED_SP];
  ip = (insn *)bp[FRAME_SAVED_IP];
  bp = (intptr_t *)bp[FRAME_SAVED_BP];

  STACK_PUSH(sp, ret_val);
  DISPATCH_JUMP();
}

/*
 * FFI call — dispatches via pre-resolved ffi_resolved struct
 */
void op_ffi_call(DECL_STATE) {
  ip++;
  const ffi_resolved *res = (const ffi_resolved *)ip->ptr;

  int32_t n_args = (int32_t)bp[0];

  VM_DEBUG("FFI_CALL: kind=%d n_args=%d bp=%p\n", res->kind, n_args,
           (void *)bp);

  // args at bp[1..n_args]
  STACK_REVERSE(bp + 1, n_args);
  SYNC_GC_STACK(sp);
  intptr_t result = ffi_call_c(res, bp + 1, n_args);
  VM_DEBUG("FFI_CALL: result=%ld\n", (long)result);

  // Same as op_end
  sp = (intptr_t *)bp[FRAME_SAVED_SP];
  ip = (insn *)bp[FRAME_SAVED_IP];
  bp = (intptr_t *)bp[FRAME_SAVED_BP];

  STACK_PUSH(sp, result);
  DISPATCH_JUMP();
}

// the failure of a call of a closure of a function of the runtime with passed
// arguments, a wrong number; in a function of its own, so that the buffer of
// the name is not in the frame of the entry, which ends with a tail call
__attribute__((noreturn)) static void
ffi_closure_arity_failure(const ffi_resolved *res, intptr_t passed) {
  char name[64];
  if (res->kind == FFI_VARIADIC) {
    failure("Function %s called with incorrect arguments count. Expected: at "
            "least %d. Actual: %" PRIdPTR "\n",
            ffi_source_name(res->name, name, sizeof(name)), res->fixed_args,
            passed);
  }
  failure("Function %s called with incorrect arguments count. Expected: %d. "
          "Actual: %" PRIdPTR "\n",
          ffi_source_name(res->name, name, sizeof(name)), res->arity, passed);
}

/*
 * The entry of the closures of a function of the runtime: unlike a function of
 * the bytecode, it has no BEGIN that checks the number of the arguments of a
 * call, so the entry checks it as BEGIN does, then calls the function. A
 * variadic function needs at least the arguments before the variadic ones. The
 * failure names the function, as in the native code (the name of a function of
 * the runtime is known, unlike that of a function of the bytecode). A direct
 * call (op_ffi_call) is checked when the bytecode is loaded. All the closures
 * of the function, in every unit, have this entry: they are equal
 */
void op_ffi_closure_call(DECL_STATE) {
  const ffi_resolved *res = (const ffi_resolved *)ip[1].ptr;
  if ((res->arity >= 0 && bp[0] != res->arity) ||
      (res->kind == FFI_VARIADIC && bp[0] < res->fixed_args)) {
    ffi_closure_arity_failure(res, bp[0]);
  }
  MUSTTAIL return op_ffi_call(STATE);
}

void op_closure(DECL_STATE) {
  ip++;
  insn *target = ip->target;
  ip++;
  int32_t n_captured = ip->num;

  VM_DEBUG("CLOSURE: target=%p n_captured=%d\n", (void *)target, n_captured);

  intptr_t *args = sp - 1;
  args[0] = (intptr_t)target;
  STACK_REVERSE(args + 1, n_captured);

  SYNC_GC_STACK(args);
  void *closure = Bclosure(args, BOX(n_captured));
  sp += n_captured;
  VM_DEBUG("CLOSURE: created=%p\n", (void *)closure);
  STACK_PUSH(sp, (intptr_t)closure);
  DISPATCH();
}

void op_eof(DECL_STATE) {
  (void)ip;
  (void)bp;
  (void)sp;
#ifdef VM_LOOP_DISPATCH
  vm_loop_state.ip = NULL;
#endif
  return;
}

void op_line(DECL_STATE) {
  ip++;
  int32_t line = ip->num;
  fprintf(stderr, "LINE %d\n", line);
  (void)line;
  DISPATCH();
}
