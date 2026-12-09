The x86-32 targets and the VM of an installation (see install.t): the compiler finds the runtime and
the standard library of each target in share/Lama/x32 and share/Lama/x32-legacy, without LAMA or
-runtime; the VM finds the units of the standard library through -I, in share/Lama/x64.

  $ unset LAMA
  $ mkdir inst && tar -xf installation.tar -C inst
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
  >   "$1/lamac" -b uselist.lama && "$1/lamavm" -I "$1/../share/Lama/x64" uselist.bc; echo "-b: $?"
  > }
  $ run inst/bin
  6
  -32: 0
  6
  -m32-legacy: 0
  6
  -b: 0

The installation can be moved, and the compiler can be run through a symbolic link in another
directory:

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
  $ links/lamac -b uselist.lama && links/lamavm -I moved/share/Lama/x64 uselist.bc
  6
