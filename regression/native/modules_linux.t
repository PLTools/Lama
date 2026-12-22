The same as modules.t, for the targets built on Linux only: x86-32 with the shared runtime and with
the legacy one, and the VM. The bytecode compiler (-b) writes the interface of a unit as -c does, so
the units of a program for the VM are compiled with -b only.

  $ R=$(cd ../.. && pwd)
  $ x32 () { "$R/src/Driver.exe" -32 -runtime "$R/runtime/x32" -I "$R/runtime/x32" "$@"; }
  $ legacy () { "$R/src/Driver.exe" -m32-legacy -runtime "$R/runtime32" -I "$R/runtime32" "$@"; }
  $ bc () { "$R/src/Driver.exe" -runtime "$R/runtime" -I "$R/runtime" -b "$@"; }
  $ lamavm () { "$R/virtual_machine/lama.exe" "$@"; }

A public variable that its unit does not use:

  $ cat > Q.lama <<'EOF'
  > public q;
  > write (1)
  > EOF
  $ cat > M.lama <<'EOF'
  > import Q;
  > q := 5;
  > write (q)
  > EOF
  $ for t in x32 legacy; do
  >   mkdir $t && cp Q.lama M.lama $t && (cd $t && $t -c Q.lama && $t -I . M.lama && ./M); echo "$t: $?"
  > done
  1
  5
  x32: 0
  1
  5
  legacy: 0
  $ mkdir vm && cp Q.lama M.lama vm && cd vm
  $ bc Q.lama && cat Q.i
  I,Std;
  V,q;
  $ bc -I . M.lama && lamavm M.bc
  1
  5
  $ cd ..

A public external variable: R defines r, E exports it again; nothing defines z, nothing uses it.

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
  $ for t in x32 legacy; do
  >   mkdir $t && cp *.lama $t && (cd $t && $t -c R.lama && $t -I . -c E.lama && $t -I . M.lama && ./M); echo "$t: $?"
  > done
  8
  8
  10
  x32: 0
  8
  8
  10
  legacy: 0

In the bytecode of E, r and z are not public symbols, only external references:

  $ bc R.lama && bc -I . E.lama && bc -I . M.lama && lamavm M.bc
  8
  8
  10
  $ lamavm -d E.bc | sed -n '/^Public functions/,/^Code/p'
  Public functions:                      
  Public globals:                        
  Code:
  $ cd ..

A quote in a public name, with x86-32 and in the bytecode:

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
  $ for t in x32 legacy; do
  >   mkdir $t && cp *.lama $t && (cd $t && $t -c Prim.lama && $t -I . main.lama && ./main &&
  >     $t -c "P'.lama" && $t -I . -c Mid.lama && $t -I . usep.lama && ./usep); echo "$t: $?"
  > done
  6
  11
  42
  100
  6
  7
  x32: 0
  6
  11
  42
  100
  6
  7
  legacy: 0
  $ bc Prim.lama && cat Prim.i
  I,Std;
  F,foo$;
  V,bar$;
  V,x$y$;
  F,app$;
  $ bc -I . main.lama && lamavm main.bc
  6
  11
  42
  100
  $ lamavm -d Prim.bc | sed -n '/^Public functions/,/^Code/p' | sed 's/0x[0-9a-f]*: //'
  Public functions:                      
     foo$
     app$
  Public globals:                        
     bar$
     x$y$
  Code:
  $ bc "P'.lama" && bc -I . Mid.lama && cat Mid.i
  I,Std;
  I,P';
  F,mid;
  $ bc -I . usep.lama && lamavm usep.bc
  6
  7
  $ cd ..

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
  Error: undefined name "bar" at bar.lama:2:8
  x32: 255
  1
  2
  3
  Error: undefined name "bar" at bar.lama:2:8
  legacy: 255
  $ (cd d1 && bc Foo.lama) && (cd d2 && bc Foo.lama)
  $ bc -I d2 -I d1 bar.lama && lamavm -I d2 -I d1 bar.bc
  3
  $ bc -I d1 -I d2 bar.lama
  Error: undefined name "bar" at bar.lama:2:8
  [255]
  $ bc -I d1 -I d2 main.lama
  $ lamavm -I d1 -I d2 main.bc
  1
  $ lamavm -I d2 -I d1 main.bc
  2
