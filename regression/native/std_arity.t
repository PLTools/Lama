The functions of Std are checked as the functions of Lama (see calls.t): a direct call of one with a
wrong number of arguments is a compile-time error for every target, reported at the name; the
interface of the runtime (Std.i) gives the numbers of the arguments. The interpreters check a
program as the compiler does before they run it (-i too); they have no substring, an undefined name
there. The error comes before linking, so the x86-32 targets need no runtime of their own here.

  $ compile () {
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime $1.lama -o $1; echo "x64: $?"
  >   ../../src/Driver.exe -32 -runtime ../../runtime -I ../../runtime $1.lama -o $1; echo "x32: $?"
  >   ../../src/Driver.exe -m32-legacy -runtime ../../runtime -I ../../runtime $1.lama -o $1; echo "x32-legacy: $?"
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -b $1.lama; echo "-b: $?"
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -s $1.lama < /dev/null; echo "-s: $?"
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -i $1.lama < /dev/null; echo "-i: $?"
  > }

Fewer arguments and more, a call written as x.f, and a call in a function that is never called:

  $ compile std_call_few
  Error: function "substring" expects 3 arguments, 2 given at std_call_few.lama:2:8
  x64: 255
  Error: function "substring" expects 3 arguments, 2 given at std_call_few.lama:2:8
  x32: 255
  Error: function "substring" expects 3 arguments, 2 given at std_call_few.lama:2:8
  x32-legacy: 255
  Error: function "substring" expects 3 arguments, 2 given at std_call_few.lama:2:8
  -b: 255
  Error: undefined name "substring" at std_call_few.lama:2:8
  -s: 255
  Error: undefined name "substring" at std_call_few.lama:2:8
  -i: 255
  $ compile std_call_many
  Error: function "length" expects 1 argument, 2 given at std_call_many.lama:2:8
  x64: 255
  Error: function "length" expects 1 argument, 2 given at std_call_many.lama:2:8
  x32: 255
  Error: function "length" expects 1 argument, 2 given at std_call_many.lama:2:8
  x32-legacy: 255
  Error: function "length" expects 1 argument, 2 given at std_call_many.lama:2:8
  -b: 255
  Error: function "length" expects 1 argument, 2 given at std_call_many.lama:2:8
  -s: 255
  Error: function "length" expects 1 argument, 2 given at std_call_many.lama:2:8
  -i: 255
  $ compile std_call_dot
  Error: function "length" expects 1 argument, 2 given at std_call_dot.lama:2:10
  x64: 255
  Error: function "length" expects 1 argument, 2 given at std_call_dot.lama:2:10
  x32: 255
  Error: function "length" expects 1 argument, 2 given at std_call_dot.lama:2:10
  x32-legacy: 255
  Error: function "length" expects 1 argument, 2 given at std_call_dot.lama:2:10
  -b: 255
  Error: function "length" expects 1 argument, 2 given at std_call_dot.lama:2:10
  -s: 255
  Error: function "length" expects 1 argument, 2 given at std_call_dot.lama:2:10
  -i: 255
  $ compile std_call_none
  Error: function "read" expects 0 arguments, 1 given at std_call_none.lama:1:13
  x64: 255
  Error: function "read" expects 0 arguments, 1 given at std_call_none.lama:1:13
  x32: 255
  Error: function "read" expects 0 arguments, 1 given at std_call_none.lama:1:13
  x32-legacy: 255
  Error: function "read" expects 0 arguments, 1 given at std_call_none.lama:1:13
  -b: 255
  Error: function "read" expects 0 arguments, 1 given at std_call_none.lama:1:13
  -s: 255
  Error: function "read" expects 0 arguments, 1 given at std_call_none.lama:1:13
  -i: 255

A call of a closure of a function of Std is checked when it runs, as that of a closure of a function
of Lama: the output so far, then the failure, exit code 255. The entry of the closure checks the
number of the arguments. Here: the x86-64 code and the interpreters; see std_arity_linux.t for the
VM and the x86-32 code. A function held in a variable, a function of the runtime that takes its
arguments as an array (string), and a closure called in tail position:

  $ run () {
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime $1.lama -o $1 && ./$1; echo "x64: $?"
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -s $1.lama < /dev/null; echo "-s: $?"
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -i $1.lama < /dev/null; echo "-i: $?"
  > }

  $ run std_closure_value
  2
  *** FAILURE: Function length called with incorrect arguments count. Expected: 1. Actual: 2
  x64: 255
  2
  *** FAILURE: Function length called with incorrect arguments count. Expected: 1. Actual: 2
  -s: 255
  2
  *** FAILURE: Function length called with incorrect arguments count. Expected: 1. Actual: 2
  -i: 255
  $ run std_closure_array
  3
  *** FAILURE: Function string called with incorrect arguments count. Expected: 1. Actual: 0
  x64: 255
  3
  *** FAILURE: Function string called with incorrect arguments count. Expected: 1. Actual: 0
  -s: 255
  3
  *** FAILURE: Function string called with incorrect arguments count. Expected: 1. Actual: 0
  -i: 255
  $ run std_closure_tail
  1
  *** FAILURE: Function write called with incorrect arguments count. Expected: 1. Actual: 2
  x64: 255
  1
  *** FAILURE: Function write called with incorrect arguments count. Expected: 1. Actual: 2
  -s: 255
  1
  *** FAILURE: Function write called with incorrect arguments count. Expected: 1. Actual: 2
  -i: 255

The function of the infix operator ":" (named as the compiler names it):

  $ run std_closure_cons
  1
  *** FAILURE: Function s__Infix_58 called with incorrect arguments count. Expected: 2. Actual: 1
  x64: 255
  1
  *** FAILURE: Function s__Infix_58 called with incorrect arguments count. Expected: 2. Actual: 1
  -s: 255
  1
  *** FAILURE: Function s__Infix_58 called with incorrect arguments count. Expected: 2. Actual: 1
  -i: 255

A function that the interpreters do not have: substring, which takes its arguments as an array:

  $ x64 () { ../../src/Driver.exe -runtime ../../runtime -I ../../runtime $1.lama -o $1 && ./$1; }
  $ x64 std_closure_sub
  3
  *** FAILURE: Function substring called with incorrect arguments count. Expected: 3. Actual: 2
  [255]

A variadic function takes any number of arguments, but at least those before the variadic ones (see
varargs.t), also through a closure:

  $ x64 std_closure_vararg
  1 two
  three
  *** FAILURE: 4 five
  [255]

The interface of the runtime of an earlier version, which does not give the numbers of the arguments,
is still read; the calls of the functions of the runtime are not checked then:

  $ mkdir old && sed -E 's/,[0-9]+;$/;/' ../../runtime/Std.i > old/Std.i && cp ../../runtime/runtime.a old
  $ grep length old/Std.i
  F,length;
  $ ../../src/Driver.exe -runtime old -I old std_call_many.lama -o old_many && ./old_many
  1
  1
  $ ../../src/Driver.exe -runtime old -I old std_closure_value.lama -o old_value && ./old_value
  2
  2
