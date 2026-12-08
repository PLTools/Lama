The same as modules.t, for the targets built on Linux only: x86-32 with the shared runtime and with
the legacy one, and the VM. The bytecode compiler (-b) writes the interface of a unit as -c does, so
the units of a program for the VM are compiled with -b only.

  $ R=$(cd ../.. && pwd)
  $ x32 () { "$R/src/Driver.exe" -32 -runtime "$R/runtime/x32" -I "$R/runtime/x32" "$@"; }
  $ legacy () { "$R/src/Driver.exe" -m32-legacy -runtime "$R/runtime32" -I "$R/runtime32" "$@"; }
  $ bc () { "$R/src/Driver.exe" -runtime "$R/runtime" -I "$R/runtime" -b "$@"; }
  $ lamavm () { "$R/virtual_machine/lama.exe" "$@"; }

A program of three units for the VM, compiled with -b only; B imports A, the program imports B and
A. The interface of a unit records its imports, as with -c.

  $ mkdir chain && cd chain
  $ cat > A.lama <<'EOF'
  > public fun inc (x) { x + 1 }
  > public a = 10;
  > EOF
  $ cat > B.lama <<'EOF'
  > import A;
  > public fun twice (x) { inc (inc (x)) }
  > public infixl +++ after + (x, y) { x * 10 + y }
  > EOF
  $ cat > main.lama <<'EOF'
  > import B;
  > import A;
  > write (twice (a));
  > write (2 + 1 +++ 2)
  > EOF
  $ bc A.lama && bc -I . B.lama && bc -I . main.lama && ls
  A.bc
  A.i
  A.lama
  B.bc
  B.i
  B.lama
  main.bc
  main.i
  main.lama
  $ cat B.i
  I,Std;
  I,A;
  F,twice;
  F,i__Infix_434343;
  L,"+++",A,"+";
  $ lamavm main.bc
  12
  14
  $ cd ..

The paths given with -I are searched in the order of the options, by the compiler (-b here, for the
interfaces) and by the VM (for the bytecode files), the first one that has the unit is taken. Two
units Foo, in d1 and in d2; only the one of d2 has bar:

  $ mkdir order && cd order
  $ mkdir d1 d2
  $ cat > d1/Foo.lama <<'EOF'
  > public fun foo () { 1 }
  > EOF
  $ cat > d2/Foo.lama <<'EOF'
  > public fun foo () { 2 }
  > public fun bar () { 3 }
  > EOF
  $ cat > main.lama <<'EOF'
  > import Foo;
  > write (foo ())
  > EOF
  $ cat > bar.lama <<'EOF'
  > import Foo;
  > write (bar ())
  > EOF
  $ for t in x32 legacy; do
  >   (cd d1 && $t -c Foo.lama) && (cd d2 && $t -c Foo.lama) &&
  >   $t -I d1 -I d2 main.lama && ./main && $t -I d2 -I d1 main.lama && ./main && $t -I d2 -I d1 bar.lama && ./bar
  >   $t -I d1 -I d2 bar.lama; echo "$t: $?"
  > done
  1
  2
  3
  Error: undefined name "bar" at (2, 8)
  x32: 255
  1
  2
  3
  Error: undefined name "bar" at (2, 8)
  legacy: 255
  $ (cd d1 && bc Foo.lama) && (cd d2 && bc Foo.lama)
  $ bc -I d2 -I d1 bar.lama && lamavm -I d2 -I d1 bar.bc
  3
  $ bc -I d1 -I d2 bar.lama
  Error: undefined name "bar" at (2, 8)
  [255]
  $ bc -I d1 -I d2 main.lama
  $ lamavm -I d1 -I d2 main.bc
  1
  $ lamavm -I d2 -I d1 main.bc
  2
