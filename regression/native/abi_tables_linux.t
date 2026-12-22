The compiler, the runtimes and the VM each list the functions of the runtime that need a convention
of their own; nothing generates these lists from one another, so this test checks that they agree.
Each list is printed once, then compared with the others: an extraction that finds nothing (after a
change of the layout of a source) would show here. It reads the sources, of the legacy runtime too,
which is built on Linux only.

The variadic functions, with the number of their arguments before the variadic ones: SM.ml (the
compiler), the wrappers of the shared runtime for x86-64 and for x86-32 (printf.S), those of the
legacy runtime (gc_runtime.s) and the table of the VM (ffi.c):

  $ sed -n '/^let vararg_functions =/,/]/p' ../../src/SM.ml | grep -o '("[a-z]*", [0-9]*)' | tr -d '(",)' | sort > sm
  $ cat sm
  assert 2
  failure 1
  fprintf 2
  printf 1
  sprintf 1
  $ awk '/^#elif defined\(__i386__\)/ {exit}
  >      /^PREFIXED\(L[a-z]*\):/ {f = substr($1, 11, length($1) - 12)}
  >      /subq[ \t]+\$[0-9]+, %r11/ {n = $2; gsub(/[$,]/, "", n); print f, n}' ../../runtime/printf.S | sort > x64
  $ diff sm x64
  $ awk '/^#elif defined\(__i386__\)/ {x32 = 1}
  >      x32 && /^PREFIXED\(L[a-z]*\):/ {f = substr($1, 11, length($1) - 12)}
  >      x32 && /UNBOX_STACK_ARGS [0-9]+/ {print f, $2}' ../../runtime/printf.S | sort > x32
  $ diff sm x32
  $ awk '$1 == "VARARGS" {n = $2; gsub(/,/, "", n); print $3, n}' ../../runtime32/gc_runtime.s | sort > legacy
  $ diff sm legacy
  $ grep -o '{"[a-z]*", "B[a-z]*", false, [0-9]*}' ../../virtual_machine/ffi.c | tr -d '{}",' | awk '{print $1, $4}' | sort > vm
  $ diff sm vm

The functions of the shared runtime that take their arguments as an array: the direct calls of
X86_64.ml (safepoint_functions; x86-32 uses the same list), the entries of their closures in the
runtime (Bclosure_L<f>) and the table of the VM:

  $ sed -n '/^let safepoint_functions =/,/]/p' ../../src/X86_64.ml | grep -o 'labeled "[A-Za-z_0-9]*"' | cut -d'"' -f2 | sort > compiler
  $ cat compiler
  clone
  i__Infix_4343
  s__Infix_58
  string
  stringcat
  substring
  $ grep -o '^extern void \*Bclosure_L[A-Za-z_0-9]*' ../../runtime/runtime.c | sed 's/.*Bclosure_L//' | sort > closures
  $ diff compiler closures
  $ grep -o '{"[A-Za-z_0-9]*", NULL, true, 0}' ../../virtual_machine/ffi.c | cut -d'"' -f2 | sort > vm_arrays
  $ diff compiler vm_arrays
