#ifndef OPS_H
#define OPS_H

#include "insn.h"

/*
 * Dispatch. A handler ends by calling the handler of the next instruction
 * (threaded code); the call has to be a tail call, compiled into a jump, or the
 * C stack grows with every instruction that runs. musttail (GCC >= 15,
 * clang >= 13) guarantees it, at every optimisation level. Without musttail,
 * an optimising compiler turns these calls into jumps too (GCC at -O2 and
 * above), and a build without optimisation, or with VM_LOOP_DISPATCH defined
 * (GCC before 15 at -O1 or -Og needs it), dispatches from a loop instead: a
 * handler leaves the registers in vm_loop_state and returns to the loop in
 * vm_run, which calls the handler of the next instruction.
 */
#if defined(__has_attribute)
#  if __has_attribute(musttail)
#    define MUSTTAIL __attribute__((musttail))
#  endif
#endif
#ifndef MUSTTAIL
#  define MUSTTAIL
#  if !defined(__OPTIMIZE__) && !defined(VM_LOOP_DISPATCH)
#    define VM_LOOP_DISPATCH
#  endif
#endif

#ifdef VM_LOOP_DISPATCH
// The registers that a handler leaves for the dispatch loop; ip is NULL when
// the program ends
typedef struct {
  union insn *ip;
  intptr_t *sp;
  intptr_t *bp;
} vm_registers;
extern vm_registers vm_loop_state;
#endif

// The words of a call frame that CALL and CALLC push below the arguments:
// the number of arguments, the saved bp, ip and sp
#define FRAME_WORDS 4

// The lowest address of the VM stack, set by vm.c: a function checks when it is
// entered that the most it takes of the stack fits above it
extern uintptr_t vm_stack_limit;

void op_add(DECL_STATE);
void op_sub(DECL_STATE);
void op_mul(DECL_STATE);
void op_div(DECL_STATE);
void op_mod(DECL_STATE);

void op_lt(DECL_STATE);
void op_le(DECL_STATE);
void op_gt(DECL_STATE);
void op_ge(DECL_STATE);
void op_eq(DECL_STATE);
void op_ne(DECL_STATE);

void op_and(DECL_STATE);
void op_or(DECL_STATE);

void op_const(DECL_STATE);
void op_drop(DECL_STATE);
void op_dup(DECL_STATE);
void op_swap(DECL_STATE);

void op_elem(DECL_STATE);
void op_sta(DECL_STATE);
void op_string(DECL_STATE);
void op_barray(DECL_STATE);
void op_sexp(DECL_STATE);
void op_tag(DECL_STATE);
void op_array(DECL_STATE);

void op_jmp(DECL_STATE);
void op_cjmp_z(DECL_STATE);
void op_cjmp_nz(DECL_STATE);
void op_fail(DECL_STATE);

void op_patt_str_cmp(DECL_STATE);
void op_patt_string(DECL_STATE);
void op_patt_array(DECL_STATE);
void op_patt_sexp(DECL_STATE);
void op_patt_boxed(DECL_STATE);
void op_patt_unboxed(DECL_STATE);
void op_patt_closure(DECL_STATE);

void op_ld_glo(DECL_STATE);
void op_st_glo(DECL_STATE);
void op_ld_loc(DECL_STATE);
void op_st_loc(DECL_STATE);
void op_ld_arg(DECL_STATE);
void op_st_arg(DECL_STATE);
void op_ld_clo(DECL_STATE);
void op_st_clo(DECL_STATE);

void op_begin(DECL_STATE);
void op_begin_closure(DECL_STATE);
void op_call(DECL_STATE);
void op_callc(DECL_STATE);
void op_end(DECL_STATE);
void op_closure(DECL_STATE);
void op_ffi_call(DECL_STATE);
void op_ffi_closure_call(DECL_STATE);

void op_eof(DECL_STATE);
void op_line(DECL_STATE);

#endif // OPS_H
