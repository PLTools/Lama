The interpreters, -i (of the source) and -s (the stack machine), behave as the compiled program.

The interpreter of the source checks a program as the compiler does before it runs it: a name
defined twice in a scope (variables, functions, parameters, the names of a pattern) is an error in
every mode, reported before linking (so the x86-32 targets need no runtime of their own here):

  $ compile () {
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime $1.lama -o $1; echo "x64: $?"
  >   ../../src/Driver.exe -32 -runtime ../../runtime -I ../../runtime $1.lama -o $1; echo "x32: $?"
  >   ../../src/Driver.exe -m32-legacy -runtime ../../runtime -I ../../runtime $1.lama -o $1; echo "x32-legacy: $?"
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -b $1.lama; echo "-b: $?"
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -s $1.lama < /dev/null; echo "-s: $?"
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -i $1.lama < /dev/null; echo "-i: $?"
  > }

  $ cat > dup_var_fun.lama <<'EOF'
  > var x;
  > fun x () { 0 }
  > write (1)
  > EOF
  $ compile dup_var_fun
  Error: name "x" is already defined in the scope at (1, 5)
  x64: 255
  Error: name "x" is already defined in the scope at (1, 5)
  x32: 255
  Error: name "x" is already defined in the scope at (1, 5)
  x32-legacy: 255
  Error: name "x" is already defined in the scope at (1, 5)
  -b: 255
  Error: name "x" is already defined in the scope at (1, 5)
  -s: 255
  Error: name "x" is already defined in the scope at (1, 5)
  -i: 255
  $ cat > dup_vars.lama <<'EOF'
  > var x = 1;
  > var x = 2;
  > write (x)
  > EOF
  $ compile dup_vars
  Error: name "x" is already defined in the scope at (1, 5)
  x64: 255
  Error: name "x" is already defined in the scope at (1, 5)
  x32: 255
  Error: name "x" is already defined in the scope at (1, 5)
  x32-legacy: 255
  Error: name "x" is already defined in the scope at (1, 5)
  -b: 255
  Error: name "x" is already defined in the scope at (1, 5)
  -s: 255
  Error: name "x" is already defined in the scope at (1, 5)
  -i: 255
  $ cat > dup_funs.lama <<'EOF'
  > fun f () { 1 }
  > fun f () { 2 }
  > write (f ())
  > EOF
  $ compile dup_funs
  Error: name "f" is already defined in the scope at (1, 5)
  x64: 255
  Error: name "f" is already defined in the scope at (1, 5)
  x32: 255
  Error: name "f" is already defined in the scope at (1, 5)
  x32-legacy: 255
  Error: name "f" is already defined in the scope at (1, 5)
  -b: 255
  Error: name "f" is already defined in the scope at (1, 5)
  -s: 255
  Error: name "f" is already defined in the scope at (1, 5)
  -i: 255
  $ cat > dup_params.lama <<'EOF'
  > fun f (x, x) { x }
  > write (f (1, 2))
  > EOF
  $ compile dup_params
  Error: name "x" is already defined in the scope at (1, 11)
  x64: 255
  Error: name "x" is already defined in the scope at (1, 11)
  x32: 255
  Error: name "x" is already defined in the scope at (1, 11)
  x32-legacy: 255
  Error: name "x" is already defined in the scope at (1, 11)
  -b: 255
  Error: name "x" is already defined in the scope at (1, 11)
  -s: 255
  Error: name "x" is already defined in the scope at (1, 11)
  -i: 255
  $ cat > dup_pattern.lama <<'EOF'
  > write (case [1, 2] of [x, x] -> x esac)
  > EOF
  $ compile dup_pattern
  Error: name "x" is already defined in the scope at (1, 24)
  x64: 255
  Error: name "x" is already defined in the scope at (1, 24)
  x32: 255
  Error: name "x" is already defined in the scope at (1, 24)
  x32-legacy: 255
  Error: name "x" is already defined in the scope at (1, 24)
  -b: 255
  Error: name "x" is already defined in the scope at (1, 24)
  -s: 255
  Error: name "x" is already defined in the scope at (1, 24)
  -i: 255

The compile-time errors in code that never runs are reported too, before the program runs: a call
of a function with a wrong number of arguments, an assignment to a function, an undefined name:

  $ cat > dead_arity.lama <<'EOF'
  > fun f (a) { a }
  > fun g () { fun h (b) { f (b, b) } h }
  > write (1)
  > EOF
  $ compile dead_arity
  Error: function "f" expects 1 argument, 2 given at (2, 24)
  x64: 255
  Error: function "f" expects 1 argument, 2 given at (2, 24)
  x32: 255
  Error: function "f" expects 1 argument, 2 given at (2, 24)
  x32-legacy: 255
  Error: function "f" expects 1 argument, 2 given at (2, 24)
  -b: 255
  Error: function "f" expects 1 argument, 2 given at (2, 24)
  -s: 255
  Error: function "f" expects 1 argument, 2 given at (2, 24)
  -i: 255
  $ cat > dead_assign.lama <<'EOF'
  > fun f () { 1 }
  > write (2);
  > if 0 then f := 5 fi
  > EOF
  $ compile dead_assign
  Error: name "f" does not designate a variable at (3, 11)
  x64: 255
  Error: name "f" does not designate a variable at (3, 11)
  x32: 255
  Error: name "f" does not designate a variable at (3, 11)
  x32-legacy: 255
  Error: name "f" does not designate a variable at (3, 11)
  -b: 255
  Error: name "f" does not designate a variable at (3, 11)
  -s: 255
  Error: name "f" does not designate a variable at (3, 11)
  -i: 255
  $ cat > dead_undefined.lama <<'EOF'
  > write (3);
  > if 0 then write (y) fi
  > EOF
  $ compile dead_undefined
  Error: undefined name "y" at (2, 18)
  x64: 255
  Error: undefined name "y" at (2, 18)
  x32: 255
  Error: undefined name "y" at (2, 18)
  x32-legacy: 255
  Error: undefined name "y" at (2, 18)
  -b: 255
  Error: undefined name "y" at (2, 18)
  -s: 255
  Error: undefined name "y" at (2, 18)
  -i: 255

The interpreters do not link other units: of Std they have only their builtins (read, write,
length and string). Any other name of Std or of another unit is undefined there, reported before
the program runs; an external declaration is not supported:

  $ interpret () {
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -s $1.lama < /dev/null; echo "-s: $?"
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -i $1.lama < /dev/null; echo "-i: $?"
  > }

  $ cat > std_fun.lama <<'EOF'
  > write (length ("abc"));
  > printf ("%s\n", string ([1, "a"]))
  > EOF
  $ interpret std_fun
  Error: undefined name "printf" at (2, 1)
  -s: 255
  Error: undefined name "printf" at (2, 1)
  -i: 255
  $ cat > std_var.lama <<'EOF'
  > write (sysargs.length)
  > EOF
  $ interpret std_var
  Error: undefined name "sysargs" at (1, 8)
  -s: 255
  Error: undefined name "sysargs" at (1, 8)
  -i: 255
  $ cat > std_value.lama <<'EOF'
  > var f = hd;
  > write (f ({1}))
  > EOF
  $ interpret std_value
  Error: undefined name "hd" at (1, 9)
  -s: 255
  Error: undefined name "hd" at (1, 9)
  -i: 255
  $ cat > external.lama <<'EOF'
  > external fun e ();
  > write (e ())
  > EOF
  $ interpret external
  Error: external names ("e") not supported in evaluation
  -s: 255
  Error: external names ("e") not supported in evaluation
  -i: 255

The compiled program has them:

  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime std_fun.lama -o std_fun && ./std_fun
  3
  [1, "a"]
