The same as calls.t, for the VM, built on Linux only. A function checks the number of the arguments
it is called with (BEGIN), a call of a value checks that it is a closure (CALLC): the output so far,
then the failure, exit code 255. The bytecode has no names of functions.

  $ run () {
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -b $1.lama && ../../virtual_machine/lama.exe $1.bc; echo "vm: $?"
  > }

  $ run call_value
  6
  *** FAILURE: Function called with incorrect arguments count. Expected: 3. Actual: 0
  vm: 255
  $ run call_lambda
  31
  *** FAILURE: Function called with incorrect arguments count. Expected: 2. Actual: 3
  vm: 255
  $ run call_shadow
  3
  *** FAILURE: Function called with incorrect arguments count. Expected: 1. Actual: 2
  vm: 255
  $ run call_int
  1
  *** FAILURE: called value is not a function: 5
  vm: 255
  $ run call_sexp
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
  Error: CALL passes 2 arguments to a function of 1 at bc_off=19, target=38
  Failed to decode call_patched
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
