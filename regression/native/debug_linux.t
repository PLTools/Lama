Debug information and run-time failures of the native code (Linux; the tools of binutils). With -g
the compiler describes the program in DWARF: a line table and the functions by their source names.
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
  $ readelf --debug-dump=info,abbrev,line,frames dbg.o 2>&1 | grep -i -e warning -e error || echo "no complaints"
  no complaints
  $ if command -v llvm-dwarfdump > /dev/null; then llvm-dwarfdump --verify dbg.o | tail -1; else echo "No errors."; fi
  No errors.

The entries of the description, by depth: the functions (the top-level code of a unit is
Init<unit>; a nested function and a lambda have their source names):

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
    (DW_TAG_subprogram) Initdbg
    (DW_TAG_subprogram) many
    (DW_TAG_subprogram) inner
    (DW_TAG_subprogram) adder
    (DW_TAG_subprogram) lambda
    (DW_TAG_subprogram) walk
    (DW_TAG_subprogram) add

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

The x86-32 objects, with the shared and the legacy runtime:

  $ ../../src/Driver.exe -32 -runtime ../../runtime/x32 -I ../../runtime/x32 -g -c dbg.lama
  $ readelf --debug-dump=info,abbrev,line,frames dbg.o 2>&1 | grep -i -e warning -e error || echo "no complaints"
  no complaints
  $ if command -v llvm-dwarfdump > /dev/null; then llvm-dwarfdump --verify dbg.o | tail -1; else echo "No errors."; fi
  No errors.
  $ readelf -S dbg.o | grep stab || echo "no stabs"
  no stabs
  $ entries dbg.o
    (DW_TAG_subprogram) Initdbg
    (DW_TAG_subprogram) many
    (DW_TAG_subprogram) inner
    (DW_TAG_subprogram) adder
    (DW_TAG_subprogram) lambda
    (DW_TAG_subprogram) walk
    (DW_TAG_subprogram) add
  $ ../../src/Driver.exe -m32-legacy -runtime ../../runtime32 -I ../../runtime32 -g -c dbg.lama
  $ readelf --debug-dump=info,abbrev,line,frames dbg.o 2>&1 | grep -i -e warning -e error || echo "no complaints"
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
