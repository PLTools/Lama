Separate compilation: what a unit exports through its interface file (.i) and where the compiler
looks for the units it imports (-I), for x86-64. The same for x86-32 and the VM in modules_linux.t.

  $ R=$(cd ../.. && pwd)
  $ lamac () { "$R/src/Driver.exe" -runtime "$R/runtime" -I "$R/runtime" "$@"; }

A public variable is defined by its unit even if the unit does not use it: another unit assigns and
reads it.

  $ mkdir unused && cd unused
  $ cat > Q.lama <<'EOF'
  > public q;
  > write (1)
  > EOF
  $ cat > M.lama <<'EOF'
  > import Q;
  > q := 5;
  > write (q)
  > EOF
  $ lamac -c Q.lama && cat Q.i
  I,Std;
  V,q;
  $ lamac -I . M.lama && ./M
  1
  5
  $ cd ..

A public external variable is not: another unit (or the runtime) defines it, here R, and E exports
it again. A public external variable that no unit defines can be declared as long as nothing uses it.

  $ mkdir external && cd external
  $ cat > R.lama <<'EOF'
  > public r = 7;
  > r := r + 1
  > EOF
  $ cat > E.lama <<'EOF'
  > import R;
  > public external r;
  > public external z;
  > write (r)
  > EOF
  $ cat > M.lama <<'EOF'
  > import E;
  > write (r);
  > r := 10;
  > write (r)
  > EOF
  $ lamac -c R.lama && lamac -I . -c E.lama && cat E.i
  I,Std;
  I,R;
  V,r;
  V,z;
  $ lamac -I . M.lama && ./M
  8
  8
  10
  $ cd ..

A quote in a public name: in the interface, as in the assembly code, the name has a dollar sign in
its place (no identifier of the source has one).

  $ mkdir quote && cd quote
  $ cat > Prim.lama <<'EOF'
  > public fun foo' (x) { x + 1 }
  > public bar' = 5;
  > public x'y' = 10;
  > public fun app' (f, x) { f (x) }
  > EOF
  $ cat > main.lama <<'EOF'
  > import Prim;
  > var f = foo';
  > write (foo' (bar'));
  > write (f (x'y'));
  > write (app' (foo', 41));
  > bar' := 100;
  > write (bar')
  > EOF
  $ lamac -c Prim.lama && cat Prim.i
  I,Std;
  F,foo$;
  V,bar$;
  V,x$y$;
  F,app$;
  $ lamac -I . main.lama && ./main
  6
  11
  42
  100

A quote in the name of a unit: the name of its initialization procedure has a dollar sign in its
place. Mid imports P', so its interface has the name of P' (and the program is linked with P'.o):

  $ cat > "P'.lama" <<'EOF'
  > public fun p () { write (7) }
  > write (6)
  > EOF
  $ cat > Mid.lama <<'EOF'
  > import P';
  > public fun mid () { p () }
  > EOF
  $ cat > usep.lama <<'EOF'
  > import Mid;
  > mid ()
  > EOF
  $ lamac -c "P'.lama" && lamac -I . -c Mid.lama && cat Mid.i
  I,Std;
  I,P';
  F,mid;
  $ lamac -I . usep.lama && ./usep
  6
  7
  $ cd ..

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
  Error: undefined name "bar" at bar.lama:2:8
  [255]
