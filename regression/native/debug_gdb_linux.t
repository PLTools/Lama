Debugging native programs compiled with -g with GDB (Linux, if GDB is installed), on x86-64, x86-32
(-32) and x86-32 with the legacy runtime (-m32-legacy), see debug_linux.t: breakpoints at functions,
by their source names, and at lines; backtraces with the lines and the arguments; the local
variables and the parameters, in the innermost frame and in the frames of the callers. The printer
of gdb/.gdbinit shows the values as the function "string" does.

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
  > write (walk ({10, 20}));
  > write (adder (5) (7));
  > write (counter)
  > EOF
  $ cat > session <<'EOF'
  > break add
  > run
  > bt
  > info args
  > info locals
  > p counter
  > p/r x
  > up
  > info args
  > info locals
  > delete
  > break dbg.lama:12
  > continue
  > info args
  > delete
  > break lambda
  > continue
  > bt
  > info args
  > info locals
  > pc 0
  > pp 85
  > delete
  > continue
  > EOF
  $ debug () {
  >   gdb -nx -batch -iex 'set debuginfod enabled off' -iex 'set disable-randomization off' \
  >     -ex 'source ../../gdb/.gdbinit' -ex 'set filename-display basename' -ex 'set print address off' \
  >     -x session "$@" 2>&1 | grep -v -e '^\[' -e '^Using host libthread_db'
  > }

x86-64:

  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -g dbg.lama -o dbg
  $ debug ./dbg
  Breakpoint 1: file dbg.lama, line 4.
  
  Breakpoint 1, add (x=10, y=1) at dbg.lama:4
  4	  var s = x + y;
  #0  add (x=10, y=1) at dbg.lama:4
  #1  walk (l={10, 20}) at dbg.lama:12
  #2  main () at dbg.lama:20
  x = 10
  y = 1
  s = 0
  $1 = 0
  $2 = 21
  #1  walk (l={10, 20}) at dbg.lama:12
  12	  | h : t -> var v = add (h, 1); v + walk (t)
  l = {10, 20}
  v = 0
  t = {20}
  h = 10
  Breakpoint 2: file dbg.lama, line 12.
  
  Breakpoint 2, walk (l={20}) at dbg.lama:12
  12	  | h : t -> var v = add (h, 1); v + walk (t)
  l = {20}
  Breakpoint 3: file dbg.lama, line 17.
  32
  
  Breakpoint 3, lambda (z=7) at dbg.lama:17
  17	  fun (z) { add (z, k) }
  #0  lambda (z=7) at dbg.lama:17
  #1  main () at dbg.lama:21
  z = 7
  k = 5
  5
  42
  12
  3

x86-32:

  $ ../../src/Driver.exe -32 -runtime ../../runtime/x32 -I ../../runtime/x32 -g dbg.lama -o dbg
  $ debug ./dbg
  Breakpoint 1: file dbg.lama, line 4.
  
  Breakpoint 1, add (x=10, y=1) at dbg.lama:4
  4	  var s = x + y;
  #0  add (x=10, y=1) at dbg.lama:4
  #1  walk (l={10, 20}) at dbg.lama:12
  #2  main () at dbg.lama:20
  x = 10
  y = 1
  s = 0
  $1 = 0
  $2 = 21
  #1  walk (l={10, 20}) at dbg.lama:12
  12	  | h : t -> var v = add (h, 1); v + walk (t)
  l = {10, 20}
  v = 0
  t = {20}
  h = 10
  Breakpoint 2: file dbg.lama, line 12.
  
  Breakpoint 2, walk (l={20}) at dbg.lama:12
  12	  | h : t -> var v = add (h, 1); v + walk (t)
  l = {20}
  Breakpoint 3: file dbg.lama, line 17.
  32
  
  Breakpoint 3, lambda (z=7) at dbg.lama:17
  17	  fun (z) { add (z, k) }
  #0  lambda (z=7) at dbg.lama:17
  #1  main () at dbg.lama:21
  z = 7
  k = 5
  5
  42
  12
  3

x86-32 with the legacy runtime:

  $ ../../src/Driver.exe -m32-legacy -runtime ../../runtime32 -I ../../runtime32 -g dbg.lama -o dbg
  $ debug ./dbg
  Breakpoint 1: file dbg.lama, line 4.
  
  Breakpoint 1, add (x=10, y=1) at dbg.lama:4
  4	  var s = x + y;
  #0  add (x=10, y=1) at dbg.lama:4
  #1  walk (l={10, 20}) at dbg.lama:12
  #2  main () at dbg.lama:20
  x = 10
  y = 1
  s = 0
  $1 = 0
  $2 = 21
  #1  walk (l={10, 20}) at dbg.lama:12
  12	  | h : t -> var v = add (h, 1); v + walk (t)
  l = {10, 20}
  v = 0
  t = {20}
  h = 10
  Breakpoint 2: file dbg.lama, line 12.
  
  Breakpoint 2, walk (l={20}) at dbg.lama:12
  12	  | h : t -> var v = add (h, 1); v + walk (t)
  l = {20}
  Breakpoint 3: file dbg.lama, line 17.
  32
  
  Breakpoint 3, lambda (z=7) at dbg.lama:17
  17	  fun (z) { add (z, k) }
  #0  lambda (z=7) at dbg.lama:17
  #1  main () at dbg.lama:21
  z = 7
  k = 5
  5
  42
  12
  3

The printer shows the whole names of the constructors of S-expressions, also those that share their
first 10 characters (5 on x86-32):

  $ cat > tags.lama <<'EOF'
  > fun show (x) {
  >   x
  > }
  > 
  > show (Abcdefghijklmnop (1, Abcdefghijklmnoq, {Abcde1, Abcde2 (Abcdef')}))
  > EOF
  $ cat > tags_session <<'EOF'
  > break show
  > run
  > info args
  > EOF
  $ for t in -64 -32 -m32-legacy; do
  >   case $t in -32) r=../../runtime/x32 ;; -m32-legacy) r=../../runtime32 ;; *) r=../../runtime ;; esac
  >   ../../src/Driver.exe $t -runtime $r -I $r -g tags.lama -o tags &&
  >   echo "$t: $(gdb -nx -batch -iex 'set debuginfod enabled off' -iex 'set disable-randomization off' \
  >     -ex 'source ../../gdb/.gdbinit' -x tags_session ./tags 2>&1 | grep '^x = ')"
  > done
  -64: x = Abcdefghijklmnop (1, Abcdefghijklmnoq, {Abcde1, Abcde2 (Abcdef')})
  -32: x = Abcdefghijklmnop (1, Abcdefghijklmnoq, {Abcde1, Abcde2 (Abcdef')})
  -m32-legacy: x = Abcdefghijklmnop (1, Abcdefghijklmnoq, {Abcde1, Abcde2 (Abcdef')})

The call frame information is right at every instruction of the code of the program, which is not
in C: GDB steps through the program one instruction at a time (and leaves the functions written in C
at once), and at each instruction finds the frames up to main, each of them in a function (wrong
call frame information gives a frame at an address out of the code). The program has tail calls (of
a function, of a closure), closures, more than six arguments, a division, a case and the entries of
the closures of functions of the runtime, which check the number of the arguments (exactly that of
length, at least the format of printf); it prints with printf, through its wrapper. The script also
shows the entries of the closures it stepped through, with the number of their instructions, and how
the program ended:

  $ cat > unwind.py <<'EOF'
  > import gdb
  > 
  > gdb.execute("break main", to_string=True)
  > gdb.execute("run", to_string=True)
  > checked, failed, entries = 0, {}, {}
  > 
  > def unwinds(frame):
  >     while frame is not None:
  >         if frame.name() is None:
  >             return False
  >         if frame.name() == "main":
  >             return True
  >         try:
  >             frame = frame.older()
  >         except gdb.error:
  >             return False
  >     return False
  > 
  > def in_c(frame):
  >     symtab = frame.find_sal().symtab
  >     if symtab is not None:
  >         return symtab.filename.endswith(".c")
  >     objfile = gdb.current_progspace().objfile_for_address(frame.pc())
  >     return objfile is None or objfile.filename != gdb.current_progspace().filename
  > 
  > while True:
  >     try:
  >         frame = gdb.newest_frame()
  >     except gdb.error:
  >         end = "the program exited"
  >         break
  >     if not unwinds(frame):
  >         name = frame.name() or "?"
  >         failed[name] = failed.get(name, 0) + 1
  >     if in_c(frame):
  >         gdb.execute("finish", to_string=True)
  >         continue
  >     checked += 1
  >     if (frame.name() or "").endswith(".closure"):
  >         entries[frame.name()] = entries.get(frame.name(), 0) + 1
  >     if frame.name() == "main" and frame.architecture().disassemble(frame.pc())[0]["asm"].startswith("ret"):
  >         end = "main returns"
  >         break
  >     gdb.execute("stepi", to_string=True)
  > 
  > print("checked: %s" % ("more than 500 instructions" if checked > 500 else checked))
  > print("failed: %s" % (", ".join("%s (%d)" % f for f in sorted(failed.items())) or "none"))
  > print("entries: %s" % (", ".join("%s (%d)" % e for e in sorted(entries.items())) or "none"))
  > print("end: %s" % end)
  > if gdb.selected_inferior().pid != 0:
  >     gdb.execute("kill", to_string=True)
  > EOF
  $ cat > prog.lama <<'EOF'
  > fun add (x, y) { x + y }
  > fun many (a, b, c, d, e, f, g, h) { a + b + c + d + e + f + g + h }
  > fun count (n, acc) { if n == 0 then acc else count (n - 1, acc + 1) fi }
  > fun adder (k) { fun (z) { z + k } }
  > fun apply (f, n) { if n == 0 then f (n) else apply (f, n - 1) fi }
  > fun div (a, b, c) { a / b + c % a }
  > fun test (x) {
  >   case x of
  >     {a, b} -> a + b
  >   | _ -> 0
  >   esac
  > }
  > var len = length, out = printf;
  > out ("%d ", len ("abc"));
  > printf ("%d\n", add (1, 2) + many (1, 2, 3, 4, 5, 6, 7, 8) + count (3, 0) + apply (adder (5), 2) + div (7, 2, 3) + test ({1, 2}))
  > EOF
  $ unwind () {
  >   gdb -nx -batch -iex 'set debuginfod enabled off' -iex 'set disable-randomization off' -x unwind.py "$@" 2>&1 |
  >     grep -e '^checked' -e '^failed' -e '^entries' -e '^end'
  > }
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime prog.lama -o prog
  $ unwind ./prog
  checked: more than 500 instructions
  failed: none
  entries: Llength.closure (2), Lprintf.closure (2)
  end: main returns
  $ ../../src/Driver.exe -32 -runtime ../../runtime/x32 -I ../../runtime/x32 prog.lama -o prog
  $ unwind ./prog
  checked: more than 500 instructions
  failed: none
  entries: Llength.closure (2), Lprintf.closure (2)
  end: main returns
  $ ../../src/Driver.exe -m32-legacy -runtime ../../runtime32 -I ../../runtime32 prog.lama -o prog
  $ unwind ./prog
  checked: more than 500 instructions
  failed: none
  entries: Llength.closure (2), Lprintf.closure (2)
  end: main returns

The failure in an entry of the closures, here of printf called with no argument: GDB steps through
the entry up to the call of failure, which does not return (the number of all the instructions
checked is not shown, as it is only that of the code of main):

  $ cat > fail.lama <<'EOF'
  > var out = printf;
  > out ()
  > EOF
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime fail.lama -o fail
  $ unwind ./fail | grep -v '^checked'
  failed: none
  entries: Lprintf.closure (11)
  end: the program exited
  $ ../../src/Driver.exe -32 -runtime ../../runtime/x32 -I ../../runtime/x32 fail.lama -o fail
  $ unwind ./fail | grep -v '^checked'
  failed: none
  entries: Lprintf.closure (7)
  end: the program exited
  $ ../../src/Driver.exe -m32-legacy -runtime ../../runtime32 -I ../../runtime32 fail.lama -o fail
  $ unwind ./fail | grep -v '^checked'
  failed: none
  entries: Lprintf.closure (7)
  end: the program exited
