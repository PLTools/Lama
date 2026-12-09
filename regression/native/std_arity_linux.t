The same as std_arity.t, for the VM and the x86-32 code (-32 with the shared runtime, -m32-legacy
with the legacy one), built on Linux only: a call of a closure of a function of Std with a wrong
number of arguments fails when it runs. The x86-32 code names the function as the x86-64 code does,
and so does the VM, which knows the names of the functions of the runtime.

  $ run () {
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -b $1.lama && ../../virtual_machine/lama.exe $1.bc; echo "vm: $?"
  >   ../../src/Driver.exe -32 -runtime ../../runtime/x32 -I ../../runtime/x32 $1.lama -o $1 && ./$1; echo "x32: $?"
  >   ../../src/Driver.exe -m32-legacy -runtime ../../runtime32 -I ../../runtime32 $1.lama -o $1 && ./$1; echo "x32-legacy: $?"
  > }

A function held in a variable, functions of the runtime that take their arguments as an array in
the shared runtime (string, substring, the infix operator ":"), and a closure called in tail
position:

  $ run std_closure_value
  2
  *** FAILURE: Function length called with incorrect arguments count. Expected: 1. Actual: 2
  vm: 255
  2
  *** FAILURE: Function length called with incorrect arguments count. Expected: 1. Actual: 2
  x32: 255
  2
  *** FAILURE: Function length called with incorrect arguments count. Expected: 1. Actual: 2
  x32-legacy: 255
  $ run std_closure_array
  3
  *** FAILURE: Function string called with incorrect arguments count. Expected: 1. Actual: 0
  vm: 255
  3
  *** FAILURE: Function string called with incorrect arguments count. Expected: 1. Actual: 0
  x32: 255
  3
  *** FAILURE: Function string called with incorrect arguments count. Expected: 1. Actual: 0
  x32-legacy: 255
  $ run std_closure_sub
  3
  *** FAILURE: Function substring called with incorrect arguments count. Expected: 3. Actual: 2
  vm: 255
  3
  *** FAILURE: Function substring called with incorrect arguments count. Expected: 3. Actual: 2
  x32: 255
  3
  *** FAILURE: Function substring called with incorrect arguments count. Expected: 3. Actual: 2
  x32-legacy: 255
  $ run std_closure_cons
  1
  *** FAILURE: Function infix : called with incorrect arguments count. Expected: 2. Actual: 1
  vm: 255
  1
  *** FAILURE: Function infix : called with incorrect arguments count. Expected: 2. Actual: 1
  x32: 255
  1
  *** FAILURE: Function infix : called with incorrect arguments count. Expected: 2. Actual: 1
  x32-legacy: 255
  $ run std_closure_tail
  1
  *** FAILURE: Function write called with incorrect arguments count. Expected: 1. Actual: 2
  vm: 255
  1
  *** FAILURE: Function write called with incorrect arguments count. Expected: 1. Actual: 2
  x32: 255
  1
  *** FAILURE: Function write called with incorrect arguments count. Expected: 1. Actual: 2
  x32-legacy: 255

A variadic function through a closure:

  $ run std_closure_vararg
  1 two
  three
  *** FAILURE: 4 five
  vm: 255
  1 two
  three
  *** FAILURE: 4 five
  x32: 255
  1 two
  three
  *** FAILURE: 4 five
  x32-legacy: 255
