The virtual machine checks a bytecode file when it loads it: a malformed file is rejected with a
message that names the file and the problem (with the offset of the instruction in the code, as
lama.exe -d prints it), and exit code 1. Nothing of the program runs.

The files are written byte by byte. i32 N prints the 4 little-endian bytes of N, op N one byte, as
escapes for printf %b; mk FILE STRINGS GLOBALS IMPORTS PUBLICS CODE writes a file with these sections
(see virtual_machine/SPEC.md).

  $ i32 () {
  >   n=$(($1 & 0xFFFFFFFF))
  >   printf '\\0%03o' $((n & 255)) $((n >> 8 & 255)) $((n >> 16 & 255)) $((n >> 24 & 255))
  > }
  $ op () { printf '\\0%03o' $(($1)); }
  $ mk () {
  >   printf %b "$2" > strings; printf %b "$4" > imports; printf %b "$5" > publics
  >   { printf LaMa
  >     printf %b "$(i32 1)$(i32 $(wc -c < strings))$(i32 $3)$(i32 $(($(wc -c < imports) / 4)))"
  >     printf %b "$(i32 $(($(wc -c < publics) / 9)))"
  >     cat strings imports publics
  >     printf %b "$6"
  >   } > $1
  > }
  $ BEGIN () { op 0x52; i32 $1; i32 $2; }
  $ CBEGIN () { op 0x53; i32 $1; i32 $2; i32 $3; }
  $ CLOSURE () { op 0x54; i32 $1; i32 $2; }
  $ CONST () { op 0x10; i32 $1; }
  $ STRING () { op 0x11; i32 $1; }
  $ SEXP () { op 0x12; i32 $1; i32 $2; }
  $ JMP () { op 0x15; i32 $1; }
  $ ST_GLO () { op 0x40; i32 $1; }
  $ CALL () { op 0x56; i32 $1; i32 $2; }
  $ END=$(op 0x16) DROP=$(op 0x18) EOF=$(op 0xFF)

The string table: "write" at offset 0 (an external reference to it is -1), "hello" at 6, "a-b" at 12.

  $ STR='write\0hello\0a-b\0'
  $ VM=../../virtual_machine/lama.exe

A well-formed program: main writes 42. Its BEGIN declares no arguments; older compilers declared 2
for the main unit, which the VM accepts as well (the other files below are written so).

  $ mk ok0.bc "$STR" 0 '' '' "$(BEGIN 0 0)$(CONST 42)$(CALL -1 1)$END$EOF"
  $ $VM ok0.bc
  42
  $ mk ok.bc "$STR" 0 '' '' "$(BEGIN 2 0)$(CONST 42)$(CALL -1 1)$END$EOF"
  $ $VM ok.bc
  42

The header.

  $ mk globals.bc "$STR" 1073741824 '' '' "$(BEGIN 2 0)$(CONST 0)$END$EOF"
  $ $VM globals.bc
  Error: globals.bc: too many global variables (1073741824, at most 16777216)
  [1]
  $ mk nonul.bc 'abc' 0 '' '' "$(BEGIN 2 0)$(CONST 0)$END$EOF"
  $ $VM nonul.bc
  Error: nonul.bc: the string table does not end with a NUL byte
  [1]

Imports and public symbols.

  $ mk import.bc "$STR" 0 "$(i32 100)" '' "$(BEGIN 2 0)$(CONST 0)$END$EOF"
  $ $VM import.bc
  Error: import.bc: import #0: name offset 100 is outside the string table (16 bytes)
  [1]
  $ mk pubglobal.bc "$STR" 1 '' "$(i32 6)$(i32 15)$(op 1)" "$(BEGIN 2 0)$(CONST 0)$END$EOF"
  $ $VM pubglobal.bc
  Error: pubglobal.bc: public global 'hello': index 15 is out of range [0, 1)
  [1]
  $ mk pubfun.bc "$STR" 0 '' "$(i32 6)$(i32 9)$(op 0)" "$(BEGIN 2 0)$(CONST 0)$END$EOF"
  $ $VM pubfun.bc
  Error: pubfun.bc: public function 'hello': code offset 0x00000009 is not the start of a function (BEGIN or BEGIN_CLOSURE)
  [1]

The code: its structure.

  $ mk nomain.bc "$STR" 0 '' '' "$EOF"
  $ $VM nomain.bc
  Error: nomain.bc: at 0x00000000: the code of a unit must start with BEGIN
  [1]
  $ mk unknown.bc "$STR" 0 '' '' "$(BEGIN 2 0)$(op 0x13)$(CONST 0)$END$EOF"
  $ $VM unknown.bc
  Error: unknown.bc: at 0x00000009: unknown opcode 0x13
  [1]
  $ mk truncated.bc "$STR" 0 '' '' "$(BEGIN 2 0)$(op 0x10)$EOF"
  $ $VM truncated.bc
  Error: truncated.bc: at 0x00000009: CONST: the operands run past the end of the code
  [1]
  $ mk noeof.bc "$STR" 0 '' '' "$(BEGIN 2 0)$(CONST 0)$(op 0x10)\0000\0000\0000$EOF"
  $ $VM noeof.bc
  Error: noeof.bc: at 0x0000000e: the last instruction runs into the final EOF byte
  [1]

Operands: strings, tags, globals, external functions.

  $ mk string.bc "$STR" 0 '' '' "$(BEGIN 2 0)$(STRING 1000)$END$EOF"
  $ $VM string.bc
  Error: string.bc: at 0x00000009: STRING: offset 1000 is outside the string table
  [1]
  $ mk tag.bc "$STR" 0 '' '' "$(BEGIN 2 0)$(SEXP 1000 0)$END$EOF"
  $ $VM tag.bc
  Error: tag.bc: at 0x00000009: SEXP: tag offset 1000 is outside the string table
  [1]
  $ mk badtag.bc "$STR" 0 '' '' "$(BEGIN 2 0)$(SEXP 12 0)$END$EOF"
  $ $VM badtag.bc
  Error: badtag.bc: at 0x00000009: SEXP: invalid tag "a-b"
  [1]
  $ mk global.bc "$STR" 1 '' '' "$(BEGIN 2 0)$(CONST 7)$(ST_GLO 100000)$END$EOF"
  $ $VM global.bc
  Error: global.bc: at 0x0000000e: global variable 100000 is out of range [0, 1)
  [1]
  $ mk extname.bc "$STR" 0 '' '' "$(BEGIN 2 0)$(CONST 0)$(CALL -1000 1)$END$EOF"
  $ $VM extname.bc
  Error: extname.bc: at 0x0000000e: CALL of an external function whose name (string offset 999) is outside the string table
  [1]
  $ mk extfun.bc "$STR" 0 '' '' "$(BEGIN 2 0)$(CONST 0)$(CALL -7 1)$END$EOF"
  $ $VM extfun.bc
  Error: extfun.bc: at 0x0000000e: undefined function 'hello'
  [1]

A call of a function of the runtime passes as many arguments as the interface of the runtime gives,
or for a variadic function at least those before the variadic ones (the compiler checks a call
against the interface it is given: a file compiled against another one, or written by hand, may
have other calls, which crashed the function or read arguments that are not there):

  $ mk ffi_more.bc 'write\0' 0 '' '' "$(BEGIN 2 0)$(CONST 1)$(CONST 2)$(CALL -1 2)$END$EOF"
  $ $VM ffi_more.bc
  Error: ffi_more.bc: at 0x00000013: CALL passes 2 arguments to the function 'write' of the runtime, which takes 1
  [1]
  $ mk ffi_fewer.bc 'length\0' 0 '' '' "$(BEGIN 2 0)$(CALL -1 0)$END$EOF"
  $ $VM ffi_fewer.bc
  Error: ffi_fewer.bc: at 0x00000009: CALL passes 0 arguments to the function 'length' of the runtime, which takes 1
  [1]
  $ mk ffi_variadic.bc 'printf\0' 0 '' '' "$(BEGIN 2 0)$(CALL -1 0)$END$EOF"
  $ $VM ffi_variadic.bc
  Error: ffi_variadic.bc: at 0x00000009: CALL passes 0 arguments to the function 'printf' of the runtime, which takes at least 1
  [1]

Jumps must land on an instruction, and the operand stack must not underflow.

  $ mk forward.bc "$STR" 0 '' '' "$(BEGIN 2 0)$(JMP 15)$(CONST 0x15151515)$END$EOF"
  $ $VM forward.bc
  Error: forward.bc: at 0x00000009: jump target 0x0000000f is not the start of an instruction
  [1]
  $ mk backward.bc "$STR" 0 '' '' "$(BEGIN 2 0)$(CONST 0x15151515)$(JMP 10)$END$EOF"
  $ $VM backward.bc
  Error: backward.bc: at 0x0000000e: jump target 0x0000000a is not the start of an instruction
  [1]
  $ mk escape.bc "$STR" 0 '' '' \
  >   "$(BEGIN 2 0)$(JMP 34)$(CONST 0)$END$(BEGIN 0 0)$(JMP 34)$(CONST 0)$END$EOF"
  $ $VM escape.bc
  Error: escape.bc: at 0x00000009: jump target 0x00000022 is outside the function
  [1]
  $ mk underflow.bc "$STR" 0 '' '' "$(BEGIN 2 0)$DROP$(CONST 0)$END$EOF"
  $ $VM underflow.bc
  Error: underflow.bc: at 0x00000009: DROP needs 1 values on the operand stack, there are 0
  [1]

A CLOSURE of a public function of another unit must capture as many variables as the function
declares: P.bc defines f with 1 captured variable, Q.bc creates a closure of f with none.

  $ mk P.bc 'f\0' 0 '' "$(i32 0)$(i32 15)$(op 0)" \
  >   "$(BEGIN 2 0)$(CONST 0)$END$(CBEGIN 0 0 1)$(CONST 0)$END$EOF"
  $ mk Q.bc 'P\0f\0' 0 "$(i32 0)" '' "$(BEGIN 2 0)$(CLOSURE -3 0)$END$EOF"
  $ $VM Q.bc
  Error: Q.bc: at 0x00000009: CLOSURE captures 0 variables, its target (BEGIN_CLOSURE at 0x0000000f in P.bc) 1
  [1]

The whole program has at most 2^24 global variables, as each unit: the error names the main unit,
which imports the others.

  $ mk G1.bc "$STR" 9000000 '' '' "$(BEGIN 0 0)$(CONST 0)$END$EOF"
  $ mk G2.bc 'G1\0' 9000000 "$(i32 0)" '' "$(BEGIN 0 0)$(CONST 0)$END$EOF"
  $ $VM G2.bc
  Error: G2.bc: too many global variables in the program (18000000, at most 16777216)
  [1]

A public function or global variable must not have the name of one of the runtime (the compiler does
not let a unit define one, see linking.t).

  $ mk length.bc 'length\0' 0 '' "$(i32 0)$(i32 0)$(op 0)" "$(BEGIN 2 0)$(CONST 0)$END$EOF"
  $ $VM length.bc
  Error: length.bc: multiple definition of function 'length', first defined in the runtime
  [1]
  $ mk sysargs.bc 'sysargs\0' 1 '' "$(i32 0)$(i32 0)$(op 1)" "$(BEGIN 2 0)$(CONST 0)$END$EOF"
  $ $VM sysargs.bc
  Error: sysargs.bc: multiple definition of global variable 'sysargs', first defined in the runtime
  [1]

A function that takes more stack than there is fails when it is called, as a deep recursion does.

  $ mk locals.bc "$STR" 0 '' '' "$(BEGIN 2 0)$(CONST 42)$(CALL -1 1)$DROP$(CALL 34 0)$END$(BEGIN 0 2147483647)$(CONST 0)$END$EOF"
  $ $VM locals.bc
  42
  *** FAILURE: stack overflow
  [255]
