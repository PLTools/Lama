A call of a function by its name with a wrong number of arguments is a compile-time error for
every target, reported at the name; the interpreter (-i) reports it when it evaluates the call. The
error comes before linking, so the x86-32 targets need no runtime of their own here.

  $ compile () {
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime $1.lama -o $1; echo "x64: $?"
  >   ../../src/Driver.exe -32 -runtime ../../runtime -I ../../runtime $1.lama -o $1; echo "x32: $?"
  >   ../../src/Driver.exe -m32-legacy -runtime ../../runtime -I ../../runtime $1.lama -o $1; echo "x32-legacy: $?"
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -b $1.lama; echo "-b: $?"
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -s $1.lama < /dev/null; echo "-s: $?"
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -i $1.lama < /dev/null; echo "-i: $?"
  > }

Fewer arguments and more:

  $ compile call_few
  Error: function "f" expects 2 arguments, 1 given at (2, 8)
  x64: 255
  Error: function "f" expects 2 arguments, 1 given at (2, 8)
  x32: 255
  Error: function "f" expects 2 arguments, 1 given at (2, 8)
  x32-legacy: 255
  Error: function "f" expects 2 arguments, 1 given at (2, 8)
  -b: 255
  Error: function "f" expects 2 arguments, 1 given at (2, 8)
  -s: 255
  Error: function "f" expects 2 arguments, 1 given at (2, 8)
  -i: 255
  $ compile call_many
  Error: function "g" expects 1 argument, 2 given at (2, 8)
  x64: 255
  Error: function "g" expects 1 argument, 2 given at (2, 8)
  x32: 255
  Error: function "g" expects 1 argument, 2 given at (2, 8)
  x32-legacy: 255
  Error: function "g" expects 1 argument, 2 given at (2, 8)
  -b: 255
  Error: function "g" expects 1 argument, 2 given at (2, 8)
  -s: 255
  Error: function "g" expects 1 argument, 2 given at (2, 8)
  -i: 255

A nested function, which the compiler calls through a closure, and a call written as x.f:

  $ compile call_nested
  Error: function "inner" expects 2 arguments, 1 given at (4, 3)
  x64: 255
  Error: function "inner" expects 2 arguments, 1 given at (4, 3)
  x32: 255
  Error: function "inner" expects 2 arguments, 1 given at (4, 3)
  x32-legacy: 255
  Error: function "inner" expects 2 arguments, 1 given at (4, 3)
  -b: 255
  Error: function "inner" expects 2 arguments, 1 given at (4, 3)
  -s: 255
  Error: function "inner" expects 2 arguments, 1 given at (4, 3)
  -i: 255
  $ compile call_method
  Error: function "add" expects 2 arguments, 1 given at (3, 10)
  x64: 255
  Error: function "add" expects 2 arguments, 1 given at (3, 10)
  x32: 255
  Error: function "add" expects 2 arguments, 1 given at (3, 10)
  x32-legacy: 255
  Error: function "add" expects 2 arguments, 1 given at (3, 10)
  -b: 255
  Error: function "add" expects 2 arguments, 1 given at (3, 10)
  -s: 255
  Error: function "add" expects 2 arguments, 1 given at (3, 10)
  -i: 255

A call of a closure is checked when it runs: the output so far, then the failure, exit code 255. The
x86-64 code and the stack machine (-s) name the function as the compiler does, the interpreter (-i)
by its name in the program, none for a lambda. Here: the x86-64 code and the interpreters; see
calls_linux.t for the VM and the x86-32 code.

  $ run () {
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime $1.lama -o $1 && ./$1; echo "x64: $?"
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -s $1.lama < /dev/null; echo "-s: $?"
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -i $1.lama < /dev/null; echo "-i: $?"
  > }

A function held in a variable, a lambda, and a closure held in a parameter named as a function
(not a call of that function):

  $ run call_value
  6
  *** FAILURE: Function g called with incorrect arguments count. Expected: 3. Actual: 0
  x64: 255
  6
  *** FAILURE: Function g called with incorrect arguments count. Expected: 3. Actual: 0
  -s: 255
  6
  *** FAILURE: Function g called with incorrect arguments count. Expected: 3. Actual: 0
  -i: 255
  $ run call_lambda
  31
  *** FAILURE: Function lambda_0_3 called with incorrect arguments count. Expected: 2. Actual: 3
  x64: 255
  31
  *** FAILURE: Function lambda_0_3 called with incorrect arguments count. Expected: 2. Actual: 3
  -s: 255
  31
  *** FAILURE: Function called with incorrect arguments count. Expected: 2. Actual: 3
  -i: 255
  $ run call_shadow
  3
  *** FAILURE: Function lambda_1 called with incorrect arguments count. Expected: 1. Actual: 2
  x64: 255
  3
  *** FAILURE: Function lambda_1 called with incorrect arguments count. Expected: 1. Actual: 2
  -s: 255
  3
  *** FAILURE: Function called with incorrect arguments count. Expected: 1. Actual: 2
  -i: 255

A call of a closure in tail position, which reuses the frame of the caller:

  $ run call_tail
  2
  *** FAILURE: Function inc called with incorrect arguments count. Expected: 1. Actual: 2
  x64: 255
  2
  *** FAILURE: Function inc called with incorrect arguments count. Expected: 1. Actual: 2
  -s: 255
  2
  *** FAILURE: Function inc called with incorrect arguments count. Expected: 1. Actual: 2
  -i: 255

An imported function: its number of arguments is not known at compile time, the function checks it
when it runs (the interpreters do not run programs with imports):

  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -c CallLib.lama
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -I . call_import.lama -o call_import
  $ ./call_import
  3
  *** FAILURE: Function add called with incorrect arguments count. Expected: 2. Actual: 1
  [255]

A call of a value that is not a function: the interpreters report it as the VM does (see
calls_linux.t); the native code does not check it yet.

  $ for f in call_int call_sexp; do
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -s $f.lama < /dev/null; echo "-s: $?"
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -i $f.lama < /dev/null; echo "-i: $?"
  > done
  1
  *** FAILURE: called value is not a function: 5
  -s: 255
  1
  *** FAILURE: called value is not a function: 5
  -i: 255
  2
  *** FAILURE: called value is not a function: A ("b", {1, 2})
  -s: 255
  2
  *** FAILURE: called value is not a function: A ("b", {1, 2})
  -i: 255
