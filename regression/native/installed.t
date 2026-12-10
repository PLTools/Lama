An installation has the compiler in bin/ and the runtime and the standard library of each target in
share/Lama/ (x64, x32, x32-legacy). The compiler finds them from its own executable, without LAMA
or -runtime, wherever the installation is, also through a symbolic link. The x86-32 targets and the
VM are in installed_linux.t.

The installation is made as dune install makes it: installation.sh copies the files that
Lama.install lists, with their paths under the prefix, from the installation that dune makes in the
build for this test (see the dune file).

  $ unset LAMA
  $ sh installation.sh ../../Lama.install inst
  $ ls inst/bin | grep lamac
  lamac
  $ (cd inst/share/Lama/x64 && LC_ALL=C ls runtime.a Std.i List.i List.o List.lama)
  List.i
  List.lama
  List.o
  Std.i
  runtime.a

A program that imports a unit of the standard library, and one for the interpreters, which have only
their builtins:

  $ cat > uselist.lama <<'EOF'
  > import List;
  > write (foldl (fun (x, y) {x + y}, 0, {1, 2, 3}))
  > EOF
  $ cat > fact.lama <<'EOF'
  > fun fact (n) { if n < 2 then 1 else n * fact (n - 1) fi }
  > write (fact (10))
  > EOF
  $ run () {
  >   "$1" uselist.lama && ./uselist; echo "build: $?"
  >   "$1" -c uselist.lama; echo "-c: $?"
  >   "$1" -i fact.lama; echo "-i: $?"
  >   "$1" -s fact.lama; echo "-s: $?"
  > }
  $ run inst/bin/lamac
  6
  build: 0
  -c: 0
  3628800
  -i: 0
  3628800
  -s: 0

The installation can be moved:

  $ mv inst moved
  $ run moved/bin/lamac
  6
  build: 0
  -c: 0
  3628800
  -i: 0
  3628800
  -s: 0

The compiler can be run through a symbolic link in another directory (a link to a link too, and
found in PATH): the installation is that of the executable the links lead to.

  $ mkdir links && ln -s ../moved/bin/lamac links/lamac && ln -s lamac links/lc
  $ run links/lamac
  6
  build: 0
  -c: 0
  3628800
  -i: 0
  3628800
  -s: 0
  $ run links/lc
  6
  build: 0
  -c: 0
  3628800
  -i: 0
  3628800
  -s: 0
  $ (PATH=$PWD/links:$PATH; run lc)
  6
  build: 0
  -c: 0
  3628800
  -i: 0
  3628800
  -s: 0

LAMA, then -runtime given instead, are taken before the installation (a directory without the
runtime is an error); -runtime is taken before LAMA:

  $ LAMA=nowhere moved/bin/lamac -i fact.lama
  Error: could not find an interface file for import "Std" in the runtime directory "nowhere/x64"
  [255]
  $ moved/bin/lamac -runtime nowhere -i fact.lama
  Error: could not find an interface file for import "Std" in the runtime directory "nowhere"
  [255]
  $ LAMA=nowhere moved/bin/lamac -runtime moved/share/Lama/x64 -i fact.lama
  3628800

A compiler that is not installed, as the one in the build tree, has no runtime directory unless LAMA
or -runtime gives it. Every mode needs the runtime directory, for the interface Std.i (the
interpreters check the names of a program against it too); -v and -h do not:

  $ mkdir -p bare/bin && cp moved/bin/lamac bare/bin/lamac
  $ for m in "" -c -b -s -i; do bare/bin/lamac $m fact.lama; echo "$m: $?"; done
  Error: the runtime is not found: set LAMA or use -runtime
  : 255
  Error: the runtime is not found: set LAMA or use -runtime
  -c: 255
  Error: the runtime is not found: set LAMA or use -runtime
  -b: 255
  Error: the runtime is not found: set LAMA or use -runtime
  -s: 255
  Error: the runtime is not found: set LAMA or use -runtime
  -i: 255
  $ ../../src/Driver.exe -i fact.lama
  Error: the runtime is not found: set LAMA or use -runtime
  [255]
  $ bare/bin/lamac -v | grep -c '^Version '
  1
  $ bare/bin/lamac -h | head -1
  Lama compiler. (C) JetBrains Research, 2017-2024.
  $ LAMA=$PWD/moved/share/Lama bare/bin/lamac -i fact.lama
  3628800
