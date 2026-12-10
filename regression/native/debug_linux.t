Debug information and run-time failures of the native code (Linux; the tools of binutils). With -g
the compiler describes the program in DWARF: a line table, the functions by their source names, with
their parameters, local variables and the lexical blocks of their scopes, and the global variables.
Without -g there is no debug information. Every function has call frame information (CFI), with
which a debugger and the runtime find the frames of the callers. The tests with GDB are in
debug_gdb_linux.t.

  $ cat > dbg.lama <<'EOF'
  > var counter = 0;
  > 
  > fun add (x, y) {
  >   var s = x + y;
  >   counter := counter + 1;
  >   s
  > }
  > 
  > fun walk (l) {
  >   case l of
  >     {}    -> 0
  >   | h : t -> var v = add (h, 1); v + walk (t)
  >   esac
  > }
  > 
  > fun adder (k) {
  >   fun (z) { add (z, k) }
  > }
  > 
  > fun many (a, b, c, d, e, f, g, h) {
  >   fun inner (x) { x + h }
  >   inner (a)
  > }
  > 
  > write (walk ({10, 20}));
  > write (adder (5) (7));
  > write (many (1, 2, 3, 4, 5, 6, 7, 8));
  > write (counter)
  > EOF

The x86-64 object. readelf reads its debug information without a complaint, and llvm-dwarfdump, if
it is installed, verifies it:

  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -g -c dbg.lama
  $ readelf --debug-dump=info,abbrev,line,loc,frames dbg.o 2>&1 | grep -i -e warning -e error || echo "no complaints"
  no complaints
  $ if command -v llvm-dwarfdump > /dev/null; then llvm-dwarfdump --verify dbg.o | tail -1; else echo "No errors."; fi
  No errors.

The entries of the description, by depth: the type of the variables (a word, which the printers of
gdb/.gdbinit decode), the global variable, the functions (the top-level code of a unit is
Init<unit>; a nested function and a lambda have their source names), their parameters and variables
with their locations. The variables of a scope are in a lexical block. The arguments of a function in
registers are in a list of locations: the registers, or the words where the code saves them around a
call. The arguments after the sixth are in the frame of the caller, the variables of the scopes in
the frame (relative to the canonical frame address), a captured variable in the closure in r15:

  $ entries () {
  >   readelf --debug-dump=info $1 | awk '
  >     /Abbrev Number: [1-9]/ { depth = substr ($1, 2, 1); tag = $NF; next }
  >     /DW_AT_name/ && tag !~ /compile_unit/ { name = $NF; if (tag !~ /variable|parameter/) printf "%*s%s %s\n", 2 * depth, "", tag, name }
  >     /DW_AT_location/ && tag ~ /variable|parameter/ {
  >       if ($0 ~ /location list/) location = "(location list)"
  >       else { match ($0, /\(DW_OP.*\)/); location = substr ($0, RSTART, RLENGTH); sub (/DW_OP_addr: [0-9a-f]+/, "DW_OP_addr", location) }
  >       printf "%*s%s %s %s\n", 2 * depth, "", tag, name, location }'
  > }
  $ entries dbg.o
    (DW_TAG_base_type) long
    (DW_TAG_typedef) lama_value
    (DW_TAG_variable) counter (DW_OP_addr)
    (DW_TAG_subprogram) Initdbg
    (DW_TAG_subprogram) many
      (DW_TAG_formal_parameter) a (location list)
      (DW_TAG_formal_parameter) b (location list)
      (DW_TAG_formal_parameter) c (location list)
      (DW_TAG_formal_parameter) d (location list)
      (DW_TAG_formal_parameter) e (location list)
      (DW_TAG_formal_parameter) f (location list)
      (DW_TAG_formal_parameter) g (DW_OP_fbreg: 0)
      (DW_TAG_formal_parameter) h (DW_OP_fbreg: 8)
    (DW_TAG_subprogram) inner
      (DW_TAG_formal_parameter) x (location list)
      (DW_TAG_variable) h (location list)
    (DW_TAG_subprogram) adder
      (DW_TAG_formal_parameter) k (location list)
    (DW_TAG_subprogram) lambda
      (DW_TAG_formal_parameter) z (location list)
      (DW_TAG_variable) k (location list)
    (DW_TAG_subprogram) walk
      (DW_TAG_formal_parameter) l (location list)
        (DW_TAG_variable) t (DW_OP_fbreg: -24)
        (DW_TAG_variable) h (DW_OP_fbreg: -32)
          (DW_TAG_variable) v (DW_OP_fbreg: -40)
    (DW_TAG_subprogram) add
      (DW_TAG_formal_parameter) x (location list)
      (DW_TAG_formal_parameter) y (location list)
        (DW_TAG_variable) s (DW_OP_fbreg: -24)

The lines of the code, in the order of the code (a line is known where an identifier is):

  $ objdump --dwarf=decodedline dbg.o | awk '$1 == "dbg.lama" && $2 ~ /^[0-9]+$/ { print $2 }' | uniq | paste -s -d ' ' -
  1 25 26 27 28 22 21 17 10 12 4 5 6

The names of an infix operator and of the functions with a quote in their names, which is a dollar
sign, as in the assembly code:

  $ cat > names.lama <<'EOF'
  > fun f' (x') { x' }
  > infix +++ at + (a, b) { a + b }
  > fun g (y) {
  >   fun h' (z) { z +++ y }
  >   h' (y)
  > }
  > write (f' (1) +++ g (2))
  > EOF
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -g -c names.lama
  $ readelf --debug-dump=info names.o | awk '/Abbrev Number/ { tag = $NF } /DW_AT_name/ && tag == "(DW_TAG_subprogram)" { sub (/.*DW_AT_name *: /, ""); print }'
  Initnames
  g
  h$
  infix +++
  f$

No STABS any more, in the x86-64 and the x86-32 code:

  $ readelf -S dbg.o | grep stab || echo "no stabs"
  no stabs

The x86-32 objects, with the shared and the legacy runtime: the variables are in the frame, the
captured ones in the closure, which the function keeps in its frame:

  $ ../../src/Driver.exe -32 -runtime ../../runtime/x32 -I ../../runtime/x32 -g -c dbg.lama
  $ readelf --debug-dump=info,abbrev,line,loc,frames dbg.o 2>&1 | grep -i -e warning -e error || echo "no complaints"
  no complaints
  $ if command -v llvm-dwarfdump > /dev/null; then llvm-dwarfdump --verify dbg.o | tail -1; else echo "No errors."; fi
  No errors.
  $ readelf -S dbg.o | grep stab || echo "no stabs"
  no stabs
  $ entries dbg.o
    (DW_TAG_base_type) int
    (DW_TAG_typedef) lama_value
    (DW_TAG_variable) counter (DW_OP_addr)
    (DW_TAG_subprogram) Initdbg
    (DW_TAG_subprogram) many
      (DW_TAG_formal_parameter) a (DW_OP_fbreg: 0)
      (DW_TAG_formal_parameter) b (DW_OP_fbreg: 4)
      (DW_TAG_formal_parameter) c (DW_OP_fbreg: 8)
      (DW_TAG_formal_parameter) d (DW_OP_fbreg: 12)
      (DW_TAG_formal_parameter) e (DW_OP_fbreg: 16)
      (DW_TAG_formal_parameter) f (DW_OP_fbreg: 20)
      (DW_TAG_formal_parameter) g (DW_OP_fbreg: 24)
      (DW_TAG_formal_parameter) h (DW_OP_fbreg: 28)
    (DW_TAG_subprogram) inner
      (DW_TAG_formal_parameter) x (DW_OP_fbreg: 0)
      (DW_TAG_variable) h (DW_OP_fbreg: -8; DW_OP_deref; DW_OP_plus_uconst: 4)
    (DW_TAG_subprogram) adder
      (DW_TAG_formal_parameter) k (DW_OP_fbreg: 0)
    (DW_TAG_subprogram) lambda
      (DW_TAG_formal_parameter) z (DW_OP_fbreg: 0)
      (DW_TAG_variable) k (DW_OP_fbreg: -8; DW_OP_deref; DW_OP_plus_uconst: 4)
    (DW_TAG_subprogram) walk
      (DW_TAG_formal_parameter) l (DW_OP_fbreg: 0)
        (DW_TAG_variable) t (DW_OP_fbreg: -12)
        (DW_TAG_variable) h (DW_OP_fbreg: -16)
          (DW_TAG_variable) v (DW_OP_fbreg: -20)
    (DW_TAG_subprogram) add
      (DW_TAG_formal_parameter) x (DW_OP_fbreg: 0)
      (DW_TAG_formal_parameter) y (DW_OP_fbreg: 4)
        (DW_TAG_variable) s (DW_OP_fbreg: -12)
  $ ../../src/Driver.exe -m32-legacy -runtime ../../runtime32 -I ../../runtime32 -g -c dbg.lama
  $ readelf --debug-dump=info,abbrev,line,loc,frames dbg.o 2>&1 | grep -i -e warning -e error || echo "no complaints"
  no complaints

Without -g, no debug information, but a frame description for each function:

  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -c dbg.lama
  $ readelf -S dbg.o | grep -e debug -e stab || echo "no debug sections"
  no debug sections
  $ readelf --debug-dump=frames dbg.o | grep -c FDE
  7
  $ ../../src/Driver.exe -32 -runtime ../../runtime/x32 -I ../../runtime/x32 -c dbg.lama
  $ readelf -S dbg.o | grep -e debug -e stab || echo "no debug sections"
  no debug sections

The programs run the same with and without -g:

  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -g dbg.lama -o dbg
  $ ./dbg
  32
  12
  9
  3
  $ ../../src/Driver.exe -32 -runtime ../../runtime/x32 -I ../../runtime/x32 -g dbg.lama -o dbg
  $ ./dbg
  32
  12
  9
  3

A segmentation fault: the handler of SIGSEGV of the runtime prints a backtrace, which goes through
the frames of the Lama functions to main (here the signal comes from another process, while the
program waits for it in a function of the runtime; the frames in the program have no names, as the
backtrace shows only exported ones, "./segv(+0x1234) [...]" or "./segv[0x8049123]"):

  $ cat > segv.lama <<'EOF'
  > fun g (x) { system ("kill -SEGV $PPID"); x }
  > fun f (x) { g (x) + 1 }
  > f (0)
  > EOF
  $ ulimit -c 0
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime segv.lama -o segv
  $ sh -c './segv 2> err' 2> /dev/null; echo $?
  139
  $ head -1 err
  Segmentation fault in a Lama program, backtrace:
  $ test $(grep -c '^\./segv[[(]' err) -ge 5 && echo "5 frames in the program or more"
  5 frames in the program or more
  $ ../../src/Driver.exe -32 -runtime ../../runtime/x32 -I ../../runtime/x32 segv.lama -o segv
  $ sh -c './segv 2> err' 2> /dev/null; echo $?
  139
  $ head -1 err
  Segmentation fault in a Lama program, backtrace:
  $ test $(grep -c '^\./segv[[(]' err) -ge 5 && echo "5 frames in the program or more"
  5 frames in the program or more
  $ ../../src/Driver.exe -m32-legacy -runtime ../../runtime32 -I ../../runtime32 segv.lama -o segv
  $ sh -c './segv 2> err' 2> /dev/null; echo $?
  139
  $ head -1 err
  Segmentation fault in a Lama program, backtrace:
  $ test $(grep -c '^\./segv[[(]' err) -ge 5 && echo "5 frames in the program or more"
  5 frames in the program or more

A stack overflow is a failure, as in the VM (see interpreters_linux.t): the handler runs on a stack
of its own.

  $ cat > deep.lama <<'EOF'
  > fun f (n) { 1 + f (n + 1) }
  > write (1);
  > f (0)
  > EOF
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime deep.lama -o deep
  $ (ulimit -s 4096 && ./deep); echo $?
  1
  *** FAILURE: stack overflow
  255
  $ ../../src/Driver.exe -32 -runtime ../../runtime/x32 -I ../../runtime/x32 deep.lama -o deep
  $ (ulimit -s 4096 && ./deep); echo $?
  1
  *** FAILURE: stack overflow
  255
  $ ../../src/Driver.exe -m32-legacy -runtime ../../runtime32 -I ../../runtime32 deep.lama -o deep
  $ (ulimit -s 4096 && ./deep); echo $?
  1
  *** FAILURE: stack overflow
  255

The stack of an x86-32 process may end at the top of the address space: with a small stack, it
overflows within 64 KiB of the top, and the distance to the stack pointer must not wrap around. The
layout is fixed where the system lets the test turn the randomisation of the address space off (not
in a container of Docker, for example); with it, the stack is rarely so high:

  $ norandom () { if setarch -R true 2> /dev/null; then setarch -R "$@"; else "$@"; fi; }
  $ for rt in "-32 -runtime ../../runtime/x32" "-m32-legacy -runtime ../../runtime32"; do
  >   ../../src/Driver.exe $rt deep.lama -o deep && (ulimit -s 32 && norandom ./deep); echo $?
  > done
  1
  *** FAILURE: stack overflow
  255
  1
  *** FAILURE: stack overflow
  255

A deep recursion in the runtime, the printing of a deeply nested value, is a stack overflow as well:

  $ cat > nested.lama <<'EOF'
  > fun nest (n, x) { if n == 0 then x else nest (n - 1, [x, 0]) fi }
  > write (1);
  > printf ("%s\n", string (nest (1000000, 0)))
  > EOF
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime nested.lama -o nested
  $ (ulimit -s 4096 && ./nested); echo $?
  1
  *** FAILURE: stack overflow
  255
  $ ../../src/Driver.exe -32 -runtime ../../runtime/x32 -I ../../runtime/x32 nested.lama -o nested
  $ (ulimit -s 4096 && ./nested); echo $?
  1
  *** FAILURE: stack overflow
  255
  $ ../../src/Driver.exe -m32-legacy -runtime ../../runtime32 -I ../../runtime32 nested.lama -o nested
  $ (ulimit -s 4096 && ./nested); echo $?
  1
  *** FAILURE: stack overflow
  255

Another segmentation fault is not a stack overflow, also when the stack is deep: a fault at an
address far from the top of the stack.

  $ cat > deepsegv.lama <<'EOF'
  > fun f (n) { if n == 0 then system ("kill -SEGV $PPID") else 1 + f (n - 1) fi }
  > f (100000)
  > EOF
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime deepsegv.lama -o deepsegv
  $ sh -c './deepsegv 2> err' 2> /dev/null; echo $?
  139
  $ head -1 err
  Segmentation fault in a Lama program, backtrace:
  $ ../../src/Driver.exe -m32-legacy -runtime ../../runtime32 -I ../../runtime32 deepsegv.lama -o deepsegv
  $ sh -c './deepsegv 2> err' 2> /dev/null; echo $?
  139
  $ head -1 err
  Segmentation fault in a Lama program, backtrace:
