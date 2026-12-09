#include "vm.h"
#include "../runtime/gc.h"
#include "../runtime/runtime_common.h"
#include "converter.h"
#include "loader.h"
#include "memory.h"
#include "ops.h"
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/resource.h>
#include <unistd.h>

/*
 * The VM stack is VM_STACK_FACTOR times the soft limit of the stack of the
 * process (ulimit -s), so that a program recurses at least as deep as when it
 * is compiled to x86-64 code and runs with the same limit. A call takes up to
 * 1.5 times as much stack on the VM (48 bytes instead of 32 for
 * fun sum (n) { ... n + sum (n - 1) ... }), and more for a recursion through a
 * tail call, which x86-64 code turns into a jump and the VM does not (2.2 times
 * for a function that calls a closure in tail position, which calls it). With
 * 3, the VM goes 2 to 3 times as deep for the former, 1.4 times for the latter
 * (not as deep for a recursion of tail calls only, which takes no stack in
 * x86-64 code). Without a limit, and at most, the stack is VM_STACK_MAX. The
 * memory is only reserved: the system commits it as the stack grows.
 */
#define VM_STACK_FACTOR 3
#define VM_STACK_MAX ((size_t)4 << 30)
#define VM_STACK_MIN ((size_t)256 << 10)

extern void set_args(int argc, char *argv[]);

struct virtual_machine {
  bytecode **bc_arr; // Array of unique loaded bytecode units
  size_t bc_len;
  insn *code;         // Contiguous code array
  insn *entry_points; // Entry point for each unique unit
  size_t entry_points_len;
  size_t total_globals;
  intptr_t *globals;  // Globals array (at the top of the stack)
  void *ffi_data; // ffi_resolved array
  size_t ffi_count;
  void *stack_base; // The top: the globals, then the stack, growing down
  void *map_base;   // The reservation: guard page, stack, globals
  size_t map_size;
  int argc;
  char **argv;
};

static size_t round_up(size_t n, size_t to) { return (n + to - 1) / to * to; }

/*
 * The size of the VM stack, see VM_STACK_FACTOR
 */
static size_t vm_stack_size(void) {
  struct rlimit limit;
  if (getrlimit(RLIMIT_STACK, &limit) != 0 ||
      limit.rlim_cur == RLIM_INFINITY ||
      limit.rlim_cur > VM_STACK_MAX / VM_STACK_FACTOR) {
    return VM_STACK_MAX;
  }
  size_t size = (size_t)limit.rlim_cur * VM_STACK_FACTOR;
  return size < VM_STACK_MIN ? VM_STACK_MIN : size;
}

/*
 * Reserve the stack and the globals above it, with an inaccessible page below:
 * [guard page][stack: stack_size][globals: globals_size]. If the system refuses
 * so much address space (ulimit -v), try with less stack.
 */
static bool reserve_stack(virtual_machine *vm, size_t globals_count) {
  size_t page = (size_t)sysconf(_SC_PAGESIZE);
  size_t stack_size = round_up(vm_stack_size(), page);
  size_t globals_size = round_up(globals_count * sizeof(intptr_t), page);
  for (;;) {
    size_t size = page + stack_size + globals_size;
    void *base = mmap(NULL, size, PROT_READ | PROT_WRITE,
                      MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0);
    if (base != MAP_FAILED) {
      if (mprotect(base, page, PROT_NONE) != 0) {
        perror("Error: mprotect of the VM stack");
        munmap(base, size);
        return false;
      }
      vm->map_base = base;
      vm->map_size = size;
      vm->stack_base = (char *)base + size;
      vm_stack_limit = (uintptr_t)base + page;
      return true;
    }
    if (stack_size / 2 < VM_STACK_MIN) {
      perror("Error: cannot reserve the VM stack");
      return false;
    }
    stack_size = round_up(stack_size / 2, page);
  }
}

virtual_machine *vm_create(const char *main_unit_name, const char *main_path,
                           const char **paths, size_t total_paths_len) {
  search_paths search_paths = {.paths = paths, .len = total_paths_len};

  virtual_machine *vm = ALLOC(virtual_machine);
  memset(vm, 0, sizeof(virtual_machine));

  load_result lr = load(main_unit_name, main_path, &search_paths);
  if (!lr.units) {
    vm_destroy(vm);
    return NULL;
  }
  vm->bc_arr = lr.units;
  vm->bc_len = lr.units_len;

  // Compute total globals and place them at the top of the stack
  vm->total_globals = bytecode_count_globals(lr.units, lr.units_len);
  if (vm->total_globals > MAX_GLOBALS) {
    // the main unit, which is loaded last, imports all the others
    bytecode_error(lr.units[lr.units_len - 1]->path,
                   "too many global variables in the program (%zu, at most "
                   "%zu)",
                   vm->total_globals, MAX_GLOBALS);
    vm_destroy(vm);
    return NULL;
  }

  if (!reserve_stack(vm, vm->total_globals)) {
    vm_destroy(vm);
    return NULL;
  }
  vm->globals = (intptr_t *)vm->stack_base - vm->total_globals;
  for (size_t i = 0; i < vm->total_globals; i++) {
    vm->globals[i] = BOX(0);
  }

  program *prog = decode(lr.units, lr.units_len, vm->globals);
  if (!prog) {
    vm_destroy(vm);
    return NULL;
  }

  vm->code = prog->code;
  vm->entry_points = prog->entry_points;
  vm->ffi_data = prog->ffi_data;
  vm->ffi_count = prog->ffi_len;

  free(prog);

  return vm;
}

void vm_destroy(virtual_machine *vm) {
  if (!vm) {
    return;
  }
  if (vm->bc_arr) {
    for (size_t i = 0; i < vm->bc_len; i++) {
      bytecode_free(vm->bc_arr[i]);
    }
    free(vm->bc_arr);
  }
  free(vm->ffi_data);
  free(vm->code);
  free(vm->entry_points);
  if (vm->map_base) {
    munmap(vm->map_base, vm->map_size);
  }
  free(vm);
}

void vm_set_args(virtual_machine *vm, int argc, char *argv[]) {
  vm->argc = argc;
  vm->argv = argv;
}

void vm_run(virtual_machine *vm) {
  __init();
  __gc_stack_bottom = (uintptr_t)vm->stack_base;
  // set_args allocates: the collector must scan the globals already (as SYNC_GC_STACK(sp) does)
  __gc_stack_top = (uintptr_t)(vm->globals - 1);
  set_args(vm->argc, vm->argv);

  insn *ip = vm->entry_points;
  intptr_t *sp = vm->globals;
  intptr_t *bp = NULL;

#ifdef VM_LOOP_DISPATCH
  // each handler returns here, with the registers for the next one (see ops.h)
  vm_loop_state = (vm_registers){ip, sp, bp};
  while (vm_loop_state.ip) {
    vm_registers r = vm_loop_state;
    r.ip->func(r.ip, r.sp, r.bp);
  }
#else
  ip->func(ip, sp, bp);
#endif

  __shutdown();
}
