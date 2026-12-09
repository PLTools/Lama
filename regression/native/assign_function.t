Only a variable can be assigned: assignment to the name of a function (global, local, of an
enclosing function, builtin or of the standard library, imported) is an error for every target,
reported at the name. The compiler reports it before linking, so the x86-32 targets need no runtime
of their own here; it checks the program for the interpreter (-i) too, before it runs.

A global function:

  $ cat > global.lama <<'EOF'
  > fun f () { 1 }
  > f := 5;
  > write (f ())
  > EOF
  $ ../../src/Driver.exe -i -runtime ../../runtime -I ../../runtime global.lama < /dev/null
  Error: name "f" does not designate a variable at global.lama:2:1
  [255]
  $ ../../src/Driver.exe -s -runtime ../../runtime -I ../../runtime global.lama < /dev/null
  Error: name "f" does not designate a variable at global.lama:2:1
  [255]
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -b global.lama
  Error: name "f" does not designate a variable at global.lama:2:1
  [255]
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime global.lama -o global
  Error: name "f" does not designate a variable at global.lama:2:1
  [255]
  $ ../../src/Driver.exe -32 -runtime ../../runtime -I ../../runtime global.lama -o global
  Error: name "f" does not designate a variable at global.lama:2:1
  [255]
  $ ../../src/Driver.exe -m32-legacy -runtime ../../runtime -I ../../runtime global.lama -o global
  Error: name "f" does not designate a variable at global.lama:2:1
  [255]

A local function:

  $ cat > local.lama <<'EOF'
  > fun outer (a) {
  >   fun inner () { a }
  >   inner := 5;
  >   inner ()
  > }
  > write (outer (3))
  > EOF
  $ ../../src/Driver.exe -i -runtime ../../runtime -I ../../runtime local.lama < /dev/null
  Error: name "inner" does not designate a variable at local.lama:3:3
  [255]
  $ ../../src/Driver.exe -s -runtime ../../runtime -I ../../runtime local.lama < /dev/null
  Error: name "inner" does not designate a variable at local.lama:3:3
  [255]
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -b local.lama
  Error: name "inner" does not designate a variable at local.lama:3:3
  [255]
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime local.lama -o local
  Error: name "inner" does not designate a variable at local.lama:3:3
  [255]
  $ ../../src/Driver.exe -32 -runtime ../../runtime -I ../../runtime local.lama -o local
  Error: name "inner" does not designate a variable at local.lama:3:3
  [255]
  $ ../../src/Driver.exe -m32-legacy -runtime ../../runtime -I ../../runtime local.lama -o local
  Error: name "inner" does not designate a variable at local.lama:3:3
  [255]

A function of the enclosing function, which a nested one captures (the position is that of the
name, after the blanks and the comment before it):

  $ cat > captured.lama <<'EOF'
  > fun outer (a) {
  >   fun inner () { a }
  >   fun other () {
  >     -- inner is a function of outer
  >     inner := 5; 0
  >   }
  >   other ();
  >   inner ()
  > }
  > write (outer (3))
  > EOF
  $ ../../src/Driver.exe -i -runtime ../../runtime -I ../../runtime captured.lama < /dev/null
  Error: name "inner" does not designate a variable at captured.lama:5:5
  [255]
  $ ../../src/Driver.exe -s -runtime ../../runtime -I ../../runtime captured.lama < /dev/null
  Error: name "inner" does not designate a variable at captured.lama:5:5
  [255]
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -b captured.lama
  Error: name "inner" does not designate a variable at captured.lama:5:5
  [255]
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime captured.lama -o captured
  Error: name "inner" does not designate a variable at captured.lama:5:5
  [255]
  $ ../../src/Driver.exe -32 -runtime ../../runtime -I ../../runtime captured.lama -o captured
  Error: name "inner" does not designate a variable at captured.lama:5:5
  [255]
  $ ../../src/Driver.exe -m32-legacy -runtime ../../runtime -I ../../runtime captured.lama -o captured
  Error: name "inner" does not designate a variable at captured.lama:5:5
  [255]

A global function, from a lambda:

  $ cat > lambda.lama <<'EOF'
  > fun f () { 1 }
  > var g = fun () { f := 5; 0 };
  > write (g ())
  > EOF
  $ ../../src/Driver.exe -i -runtime ../../runtime -I ../../runtime lambda.lama < /dev/null
  Error: name "f" does not designate a variable at lambda.lama:2:18
  [255]
  $ ../../src/Driver.exe -s -runtime ../../runtime -I ../../runtime lambda.lama < /dev/null
  Error: name "f" does not designate a variable at lambda.lama:2:18
  [255]
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -b lambda.lama
  Error: name "f" does not designate a variable at lambda.lama:2:18
  [255]
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime lambda.lama -o lambda
  Error: name "f" does not designate a variable at lambda.lama:2:18
  [255]
  $ ../../src/Driver.exe -32 -runtime ../../runtime -I ../../runtime lambda.lama -o lambda
  Error: name "f" does not designate a variable at lambda.lama:2:18
  [255]
  $ ../../src/Driver.exe -m32-legacy -runtime ../../runtime -I ../../runtime lambda.lama -o lambda
  Error: name "f" does not designate a variable at lambda.lama:2:18
  [255]

A function of the standard library ("length" is also a builtin of the interpreter), from a function:

  $ cat > builtin.lama <<'EOF'
  > fun size (xs) {
  >   length := 0;
  >   length (xs)
  > }
  > write (size ("abc"))
  > EOF
  $ ../../src/Driver.exe -i -runtime ../../runtime -I ../../runtime builtin.lama < /dev/null
  Error: name "length" does not designate a variable at builtin.lama:2:3
  [255]
  $ ../../src/Driver.exe -s -runtime ../../runtime -I ../../runtime builtin.lama < /dev/null
  Error: name "length" does not designate a variable at builtin.lama:2:3
  [255]
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -b builtin.lama
  Error: name "length" does not designate a variable at builtin.lama:2:3
  [255]
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime builtin.lama -o builtin
  Error: name "length" does not designate a variable at builtin.lama:2:3
  [255]
  $ ../../src/Driver.exe -32 -runtime ../../runtime -I ../../runtime builtin.lama -o builtin
  Error: name "length" does not designate a variable at builtin.lama:2:3
  [255]
  $ ../../src/Driver.exe -m32-legacy -runtime ../../runtime -I ../../runtime builtin.lama -o builtin
  Error: name "length" does not designate a variable at builtin.lama:2:3
  [255]

A function of another unit; its variables can be assigned. The interpreters do not link other
units: their names are undefined there (-i reports the same):

  $ cat > Unit.lama <<'EOF'
  > public fun g () { 1 }
  > public v = 2;
  > EOF
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -c Unit.lama
  $ cat > imported.lama <<'EOF'
  > import Unit;
  > v := 3;
  > g := 5;
  > write (g ())
  > EOF
  $ ../../src/Driver.exe -s -runtime ../../runtime -I ../../runtime -I . imported.lama < /dev/null
  Error: undefined name "v" at imported.lama:2:1
  [255]
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -I . -b imported.lama
  Error: name "g" does not designate a variable at imported.lama:3:1
  [255]
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -I . imported.lama -o imported
  Error: name "g" does not designate a variable at imported.lama:3:1
  [255]
  $ ../../src/Driver.exe -32 -runtime ../../runtime -I ../../runtime -I . imported.lama -o imported
  Error: name "g" does not designate a variable at imported.lama:3:1
  [255]
  $ ../../src/Driver.exe -m32-legacy -runtime ../../runtime -I ../../runtime -I . imported.lama -o imported
  Error: name "g" does not designate a variable at imported.lama:3:1
  [255]

A name bound by a pattern is a variable, also when a function has the same name (../test120.lama
has the other variables named like functions):

  $ cat > pattern.lama <<'EOF'
  > fun f () { 1 }
  > case 2 of f -> f := f + 1; write (f) esac;
  > write (f ())
  > EOF
  $ ../../src/Driver.exe -i -runtime ../../runtime -I ../../runtime pattern.lama < /dev/null
  3
  1
  $ ../../src/Driver.exe -s -runtime ../../runtime -I ../../runtime pattern.lama < /dev/null
  3
  1
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime pattern.lama -o pattern
  $ ./pattern
  3
  1
