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
