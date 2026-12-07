#include "vm.h"
#include "../runtime/gc.h"
#include "../runtime/runtime_common.h"
#include "converter.h"
#include "loader.h"
#include "memory.h"
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>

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
  void *stack_base;
  size_t stack_size;
  int argc;
  char **argv;
};

virtual_machine *vm_create(const char *main_unit_name, const char **paths,
                           size_t total_paths_len) {
  search_paths search_paths = {.paths = paths, .len = total_paths_len};

  virtual_machine *vm = ALLOC(virtual_machine);
  memset(vm, 0, sizeof(virtual_machine));
  vm->stack_base = MAP_FAILED;

  load_result lr = load(main_unit_name, &search_paths);
  if (!lr.units) {
    vm_destroy(vm);
    return NULL;
  }
  vm->bc_arr = lr.units;
  vm->bc_len = lr.units_len;

  // Compute total globals and place at the top of the stack, above 8 MiB for
  // the stack itself
  vm->total_globals = bytecode_count_globals(lr.units, lr.units_len);
  if (vm->total_globals > MAX_GLOBALS) {
    fprintf(stderr, "Error: too many global variables (%zu, at most %zu)\n",
            vm->total_globals, MAX_GLOBALS);
    vm_destroy(vm);
    return NULL;
  }

  vm->stack_size = 8 * 1024 * 1024 + vm->total_globals * sizeof(intptr_t);
  void *mmap_base = mmap(NULL, vm->stack_size, PROT_READ | PROT_WRITE,
                         MAP_PRIVATE | MAP_ANONYMOUS | MAP_GROWSDOWN, -1, 0);
  if (mmap_base == MAP_FAILED) {
    perror("mmap stack");
    vm_destroy(vm);
    return NULL;
  }
  vm->stack_base = (char *)mmap_base + vm->stack_size;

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
  if (vm->stack_base && vm->stack_base != MAP_FAILED) {
    munmap((char *)vm->stack_base - vm->stack_size, vm->stack_size);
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

  ip->func(ip, sp, bp);

  __shutdown();
}
