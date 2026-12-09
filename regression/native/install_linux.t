The x86-32 targets and the VM of an installation (see install.t): the compiler finds the runtime and
the standard library of each target in share/Lama/x32 and share/Lama/x32-legacy, without LAMA or
-runtime; the VM finds the units of the standard library in share/Lama/x64, without LAMA or -I.

  $ unset LAMA
  $ sh installation.sh ../../Lama.install ../../../install/default inst
  $ LC_ALL=C ls inst/bin inst/share/Lama
  inst/bin:
  lamac
  lamavm
  
  inst/share/Lama:
  README.md
  x32
  x32-legacy
  x64
  $ for t in x32 x32-legacy; do (cd inst/share/Lama/$t && LC_ALL=C ls runtime.a Std.i List.i List.o List.lama); done
  List.i
  List.lama
  List.o
  Std.i
  runtime.a
  List.i
  List.lama
  List.o
  Std.i
  runtime.a
  $ ls inst/share/Lama/x64/List.bc
  inst/share/Lama/x64/List.bc

  $ cat > uselist.lama <<'EOF'
  > import List;
  > write (foldl (fun (x, y) {x + y}, 0, {1, 2, 3}))
  > EOF
  $ run () {
  >   "$1/lamac" -32 uselist.lama && ./uselist; echo "-32: $?"
  >   "$1/lamac" -m32-legacy uselist.lama && ./uselist; echo "-m32-legacy: $?"
  >   "$1/lamac" -b uselist.lama && "$1/lamavm" uselist.bc; echo "-b: $?"
  > }
  $ run inst/bin
  6
  -32: 0
  6
  -m32-legacy: 0
  6
  -b: 0

The installation can be moved, and the compiler and the VM can be run through a symbolic link in
another directory (a link to a link too, and found in PATH):

  $ mv inst moved
  $ run moved/bin
  6
  -32: 0
  6
  -m32-legacy: 0
  6
  -b: 0
  $ mkdir links && ln -s ../moved/bin/lamac links/lamac && ln -s ../moved/bin/lamavm links/lamavm
  $ links/lamac -32 uselist.lama && ./uselist
  6
  $ links/lamac -m32-legacy uselist.lama && ./uselist
  6
  $ links/lamac -b uselist.lama && links/lamavm uselist.bc
  6
  $ ln -s lamavm links/vm && links/vm uselist.bc
  6
  $ (PATH=$PWD/links:$PATH; vm uselist.bc)
  6

The VM looks for a unit in the directory of the bytecode file, then in the directories given with
-I, then in the standard library, which comes last as for the compiler: a unit of the program can
have the name of a unit of the standard library. A unit that is not found is an error, which names
the directories:

  $ mkdir mine && cat > mine/List.lama <<'EOF'
  > public fun foldl (f, acc, l) { 42 }
  > EOF
  $ (cd mine && ../moved/bin/lamac -b List.lama)
  $ moved/bin/lamavm -I mine uselist.bc
  42
  $ moved/bin/lamavm -I . -I mine uselist
  42
  $ moved/bin/lamavm -I . uselist
  6
  $ cat > useother.lama <<'EOF'
  > import Other;
  > write (1)
  > EOF
  $ cat > Other.lama <<'EOF'
  > public fun other () { 0 }
  > EOF
  $ moved/bin/lamac -b Other.lama && moved/bin/lamac -I . -b useother.lama && rm Other.bc
  $ moved/bin/lamavm -I mine useother.bc
  Error: useother.bc: could not find a bytecode file for import 'Other' in ".", "mine", "$TESTCASE_ROOT/moved/share/Lama/x64"
  [1]
  $ moved/bin/lamavm -I mine nounit
  Error: could not find a bytecode file for unit 'nounit' in "mine", "$TESTCASE_ROOT/moved/share/Lama/x64"
  [1]

LAMA, if it is set, gives the standard library instead of the installation, as for the compiler:

  $ LAMA=nowhere moved/bin/lamavm uselist.bc
  Error: uselist.bc: could not find a bytecode file for import 'List' in ".", "nowhere/x64"
  [1]

A VM that is not installed, as the one in the build tree, has the standard library only if LAMA
gives it (or -I):

  $ mkdir -p bare/bin && cp moved/bin/lamavm bare/bin/lamavm
  $ bare/bin/lamavm uselist.bc
  Error: uselist.bc: could not find a bytecode file for import 'List' in "."
  [1]
  $ bare/bin/lamavm uselist
  Error: could not find a bytecode file for unit 'uselist': the search path is empty
  [1]
  $ ../../virtual_machine/lama.exe uselist.bc
  Error: uselist.bc: could not find a bytecode file for import 'List' in "."
  [1]
  $ LAMA=$PWD/moved/share/Lama bare/bin/lamavm uselist.bc
  6
  $ bare/bin/lamavm -I moved/share/Lama/x64 uselist.bc
  6
