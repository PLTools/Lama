The same as calls.t, for the VM and the x86-32 code (-32 with the shared runtime, -m32-legacy with
the legacy one), built on Linux only. A function checks the number of the arguments it is called
with, a call of a value checks that it is a closure: the output so far, then the failure, exit code
255. The bytecode has no names of functions; the x86-32 code names them as the x86-64 code does.

  $ run () {
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -b $1.lama && ../../virtual_machine/lama.exe $1.bc; echo "vm: $?"
  >   ../../src/Driver.exe -32 -runtime ../../runtime/x32 -I ../../runtime/x32 $1.lama -o $1 && ./$1; echo "x32: $?"
  >   ../../src/Driver.exe -m32-legacy -runtime ../../runtime32 -I ../../runtime32 $1.lama -o $1 && ./$1; echo "x32-legacy: $?"
  > }

A function held in a variable called with too few arguments, a lambda with too many, a lambda
held in a parameter, and a closure called in tail position:

  $ run call_value
  6
  *** FAILURE: Function called with incorrect arguments count. Expected: 3. Actual: 0
  vm: 255
  6
  *** FAILURE: Function g called with incorrect arguments count. Expected: 3. Actual: 0
  x32: 255
  6
  *** FAILURE: Function g called with incorrect arguments count. Expected: 3. Actual: 0
  x32-legacy: 255
  $ run call_lambda
  31
  *** FAILURE: Function called with incorrect arguments count. Expected: 2. Actual: 3
  vm: 255
  31
  *** FAILURE: Function lambda_0_3 called with incorrect arguments count. Expected: 2. Actual: 3
  x32: 255
  31
  *** FAILURE: Function lambda_0_3 called with incorrect arguments count. Expected: 2. Actual: 3
  x32-legacy: 255
  $ run call_shadow
  3
  *** FAILURE: Function called with incorrect arguments count. Expected: 1. Actual: 2
  vm: 255
  3
  *** FAILURE: Function lambda_1 called with incorrect arguments count. Expected: 1. Actual: 2
  x32: 255
  3
  *** FAILURE: Function lambda_1 called with incorrect arguments count. Expected: 1. Actual: 2
  x32-legacy: 255
  $ run call_tail
  2
  *** FAILURE: Function called with incorrect arguments count. Expected: 1. Actual: 2
  vm: 255
  2
  *** FAILURE: Function inc called with incorrect arguments count. Expected: 1. Actual: 2
  x32: 255
  2
  *** FAILURE: Function inc called with incorrect arguments count. Expected: 1. Actual: 2
  x32-legacy: 255

A value that is not a function: an integer, a string, an S-expression, an integer called in tail
position:

  $ run call_int
  1
  *** FAILURE: called value is not a function: 5
  vm: 255
  1
  *** FAILURE: called value is not a function: 5
  x32: 255
  1
  *** FAILURE: called value is not a function: 5
  x32-legacy: 255
  $ run call_string
  3
  *** FAILURE: called value is not a function: "abc"
  vm: 255
  3
  *** FAILURE: called value is not a function: "abc"
  x32: 255
  3
  *** FAILURE: called value is not a function: "abc"
  x32-legacy: 255
  $ run call_sexp
  2
  *** FAILURE: called value is not a function: A ("b", {1, 2})
  vm: 255
  2
  *** FAILURE: called value is not a function: A ("b", {1, 2})
  x32: 255
  2
  *** FAILURE: called value is not a function: A ("b", {1, 2})
  x32-legacy: 255
  $ run call_tailint
  4
  *** FAILURE: called value is not a function: 8
  vm: 255
  4
  *** FAILURE: called value is not a function: 8
  x32: 255
  4
  *** FAILURE: called value is not a function: 8
  x32-legacy: 255

A pointer outside the heap, a FILE* from fopen: printed as an address, which changes from run to
run:

  $ run call_file 2>&1 | sed -E 's/0x[0-9a-f]+$/0x<address>/'
  5
  *** FAILURE: called value is not a function: 0x<address>
  vm: 255
  5
  *** FAILURE: called value is not a function: 0x<address>
  x32: 255
  5
  *** FAILURE: called value is not a function: 0x<address>
  x32-legacy: 255

Closures called after the heap has grown (the shared runtime) or moved (the legacy one):

  $ run call_heap
  2
  5
  9
  vm: 0
  2
  5
  9
  x32: 0
  2
  5
  9
  x32-legacy: 0

Calls of closures with the right number of arguments keep working, with the standard library:

  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -I ../../stdlib/x64 -b call_closures.lama
  $ ../../virtual_machine/lama.exe -I ../../stdlib/x64 call_closures.bc
  36
  36
  [1, "a", B (2)] 3
  12
  42
  20
  $ ../../src/Driver.exe -32 -runtime ../../runtime/x32 -I ../../runtime/x32 -I ../../stdlib/x32 call_closures.lama -o call_closures
  $ ./call_closures
  36
  36
  [1, "a", B (2)] 3
  12
  42
  20
  $ ../../src/Driver.exe -m32-legacy -runtime ../../runtime32 -I ../../runtime32 -I ../../stdlib/x32-legacy call_closures.lama -o call_closures
  $ ./call_closures
  36
  36
  [1, "a", B (2)] 3
  12
  42
  20

An imported function, whose number of arguments is not known at compile time (the native compiler
makes the interface of the module, CallLib.i):

  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -c CallLib.lama
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -b CallLib.lama
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -I . -b call_import.lama
  $ ../../virtual_machine/lama.exe call_import.bc
  3
  *** FAILURE: Function called with incorrect arguments count. Expected: 2. Actual: 1
  [255]

The x86-32 code: the imported function checks the number of the arguments as on x86-64:

  $ ../../src/Driver.exe -32 -runtime ../../runtime/x32 -I ../../runtime/x32 -c CallLib.lama
  $ ../../src/Driver.exe -32 -runtime ../../runtime/x32 -I ../../runtime/x32 -I . call_import.lama -o call_import
  $ ./call_import
  3
  *** FAILURE: Function add called with incorrect arguments count. Expected: 2. Actual: 1
  [255]
  $ ../../src/Driver.exe -m32-legacy -runtime ../../runtime32 -I ../../runtime32 -c CallLib.lama
  $ ../../src/Driver.exe -m32-legacy -runtime ../../runtime32 -I ../../runtime32 -I . call_import.lama -o call_import
  $ ./call_import
  3
  *** FAILURE: Function add called with incorrect arguments count. Expected: 2. Actual: 1
  [255]

A call within a unit with a number of arguments other than that of the function is invalid
bytecode, which the VM does not load. The compiler does not make such calls: here the number of the
arguments of the CALL of f (at 0x13 in the code, which starts at 38: after the header of 24 bytes,
the string table of 10 and an import) is changed from 1 to 2.

  $ cat > call_patched.lama <<'EOF'
  > fun f (a) { a }
  > write (f (1))
  > EOF
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -b call_patched.lama
  $ ../../virtual_machine/lama.exe call_patched.bc
  1
  $ ../../virtual_machine/lama.exe -d call_patched.bc | grep -E "string table|imports|CALL"
  Size of the string table (in bytes):   10
  Number of imports:                     1
  0x00000013:	CALL	0x00000026 1
  0x0000001c:	CALL	0xffffffff 1
  $ printf '\002' | dd of=call_patched.bc bs=1 seek=62 conv=notrunc 2> /dev/null
  $ ../../virtual_machine/lama.exe -d call_patched.bc | grep -E "CALL"
  0x00000013:	CALL	0x00000026 2
  0x0000001c:	CALL	0xffffffff 1
  $ ../../virtual_machine/lama.exe call_patched.bc
  Error: call_patched.bc: at 0x00000013: CALL passes 2 arguments to a function of 1 (target 0x00000026)
  [1]

The top-level code of the main unit declares no arguments in bytecode (the VM enters it with none).
Older compilers declared 2 (the argc and argv of the native code), and such files still load and
run: here the BEGIN at the start of the code (offset 38 in the file) is changed back to 2.

  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -b call_patched.lama
  $ ../../virtual_machine/lama.exe -d call_patched.bc | grep -E "BEGIN" | head -1
  0x00000000:	BEGIN	0 0
  $ printf '\002' | dd of=call_patched.bc bs=1 seek=39 conv=notrunc 2> /dev/null
  $ ../../virtual_machine/lama.exe -d call_patched.bc | grep -E "BEGIN" | head -1
  0x00000000:	BEGIN	2 0
  $ ../../virtual_machine/lama.exe call_patched.bc
  1
