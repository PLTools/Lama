Separate compilation: what a unit exports through its interface file (.i) and where the compiler
looks for the units it imports (-I), for x86-64. The same for x86-32 and the VM in modules_linux.t.

  $ R=$(cd ../.. && pwd)
  $ lamac () { "$R/src/Driver.exe" -runtime "$R/runtime" -I "$R/runtime" "$@"; }

The bytecode compiler (-b) writes the interface of a unit as -c does, the same file; a unit that
imports it is compiled against it.

  $ mkdir bytecode && cd bytecode
  $ cat > V.lama <<'EOF'
  > public fun g (x) { x + 1 }
  > EOF
  $ cat > U.lama <<'EOF'
  > import V;
  > public fun f (x) { g (x) }
  > public v = 1;
  > public infixl +++ after + (x, y) { x * 10 + y }
  > EOF
  $ lamac -b V.lama && lamac -I . -b U.lama && ls
  U.bc
  U.i
  U.lama
  V.bc
  V.i
  V.lama
  $ cat U.i
  I,Std;
  I,V;
  F,f;
  V,v;
  F,i__Infix_434343;
  L,"+++",A,"+";
  $ mv U.i U.b.i && lamac -I . -c U.lama && cmp U.i U.b.i
  $ cd ..

The paths given with -I are searched in the order of the options: the first one that has the unit is
taken, for its interface and for its object file alike. Two units Foo, in d1 and in d2:

  $ mkdir order && cd order
  $ mkdir d1 d2
  $ cat > d1/Foo.lama <<'EOF'
  > public fun foo () { 1 }
  > EOF
  $ cat > d2/Foo.lama <<'EOF'
  > public fun foo () { 2 }
  > public fun bar () { 3 }
  > EOF
  $ (cd d1 && lamac -c Foo.lama) && (cd d2 && lamac -c Foo.lama)
  $ cat > main.lama <<'EOF'
  > import Foo;
  > write (foo ())
  > EOF
  $ lamac -I d1 -I d2 main.lama && ./main
  1
  $ lamac -I d2 -I d1 main.lama && ./main
  2

Only Foo of d2 has bar:

  $ cat > bar.lama <<'EOF'
  > import Foo;
  > write (bar ())
  > EOF
  $ lamac -I d2 -I d1 bar.lama && ./bar
  3
  $ lamac -I d1 -I d2 bar.lama
  Error: undefined name "bar" at (2, 8)
  [255]
