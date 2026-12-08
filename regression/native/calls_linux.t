The same as calls.t, for the VM and the x86-32 code (-32 with the shared runtime, -m32-legacy with
the legacy one), built on Linux only. A function checks the number of the arguments it is called
with: the output so far, then the failure, exit code 255. The bytecode has no names of functions;
the x86-32 code names them as the x86-64 code does.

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

A call of a value checks that it is a closure (CALLC) in the VM:

  $ for f in call_int call_sexp; do
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -b $f.lama && ../../virtual_machine/lama.exe $f.bc; echo "vm: $?"
  > done
  1
  *** FAILURE: called value is not a function: 5
  vm: 255
  2
  *** FAILURE: called value is not a function: A ("b", {1, 2})
  vm: 255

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
