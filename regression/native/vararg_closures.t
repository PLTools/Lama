A variadic function of the runtime needs the arguments before the variadic ones (see varargs.t):
called through a closure with fewer, it fails as a function called with a wrong number of
arguments. The entry of the closures of the function checks it, as it checks the number of the
arguments of the other functions of the runtime (see std_arity.t). The VM and the x86-32 targets are
in vararg_closures_linux.t; the interpreters (-i, -s) have no variadic function.

  $ x64 () { ../../src/Driver.exe -runtime ../../runtime -I ../../runtime $1.lama -o $1 && ./$1; }
  $ x64 vararg_closure_printf
  1 two
  three
  *** FAILURE: Function printf called with incorrect arguments count. Expected: at least 1. Actual: 0
  [255]
  $ x64 vararg_closure_sprintf
  1
  *** FAILURE: Function sprintf called with incorrect arguments count. Expected: at least 1. Actual: 0
  [255]

Through an argument, in a tail call:

  $ x64 vararg_closure_fprintf
  one
  *** FAILURE: Function fprintf called with incorrect arguments count. Expected: at least 2. Actual: 1
  [255]
  $ x64 vararg_closure_failure
  *** FAILURE: Function failure called with incorrect arguments count. Expected: at least 1. Actual: 0
  [255]
  $ x64 vararg_closure_assert
  one
  *** FAILURE: Function assert called with incorrect arguments count. Expected: at least 2. Actual: 1
  [255]
