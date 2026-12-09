The same as vararg_closures.t for the VM and the x86-32 code (-32 with the shared runtime,
-m32-legacy with the legacy one), built on Linux only: a closure of a variadic function of the
runtime called with fewer arguments than those before the variadic ones fails.

  $ R=$(cd ../.. && pwd)
  $ run () {
  >   "$R/src/Driver.exe" -runtime "$R/runtime" -b $1.lama && "$R/virtual_machine/lama.exe" $1.bc; echo "vm: $?"
  >   "$R/src/Driver.exe" -32 -runtime "$R/runtime/x32" $1.lama -o $1 && ./$1; echo "x32: $?"
  >   "$R/src/Driver.exe" -m32-legacy -runtime "$R/runtime32" $1.lama -o $1 && ./$1; echo "x32-legacy: $?"
  > }
  $ run vararg_closure_printf
  1 two
  three
  *** FAILURE: Function printf called with incorrect arguments count. Expected: at least 1. Actual: 0
  vm: 255
  1 two
  three
  *** FAILURE: Function printf called with incorrect arguments count. Expected: at least 1. Actual: 0
  x32: 255
  1 two
  three
  *** FAILURE: Function printf called with incorrect arguments count. Expected: at least 1. Actual: 0
  x32-legacy: 255
  $ run vararg_closure_sprintf
  1
  *** FAILURE: Function sprintf called with incorrect arguments count. Expected: at least 1. Actual: 0
  vm: 255
  1
  *** FAILURE: Function sprintf called with incorrect arguments count. Expected: at least 1. Actual: 0
  x32: 255
  1
  *** FAILURE: Function sprintf called with incorrect arguments count. Expected: at least 1. Actual: 0
  x32-legacy: 255
  $ run vararg_closure_fprintf
  one
  *** FAILURE: Function fprintf called with incorrect arguments count. Expected: at least 2. Actual: 1
  vm: 255
  one
  *** FAILURE: Function fprintf called with incorrect arguments count. Expected: at least 2. Actual: 1
  x32: 255
  one
  *** FAILURE: Function fprintf called with incorrect arguments count. Expected: at least 2. Actual: 1
  x32-legacy: 255
  $ run vararg_closure_failure
  *** FAILURE: Function failure called with incorrect arguments count. Expected: at least 1. Actual: 0
  vm: 255
  *** FAILURE: Function failure called with incorrect arguments count. Expected: at least 1. Actual: 0
  x32: 255
  *** FAILURE: Function failure called with incorrect arguments count. Expected: at least 1. Actual: 0
  x32-legacy: 255
  $ run vararg_closure_assert
  one
  *** FAILURE: Function assert called with incorrect arguments count. Expected: at least 2. Actual: 1
  vm: 255
  one
  *** FAILURE: Function assert called with incorrect arguments count. Expected: at least 2. Actual: 1
  x32: 255
  one
  *** FAILURE: Function assert called with incorrect arguments count. Expected: at least 2. Actual: 1
  x32-legacy: 255
