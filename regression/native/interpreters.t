The interpreters, -i (of the source) and -s (the stack machine), behave as the compiled program.

The interpreter of the source checks a program as the compiler does before it runs it: a name
defined twice in a scope (variables, functions, parameters, the names of a pattern) is an error in
every mode, reported at the second definition, before linking (so the x86-32 targets need no runtime
of their own here):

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
  Error: name "x" is already defined in the scope at dup_var_fun.lama:2:5
  x64: 255
  Error: name "x" is already defined in the scope at dup_var_fun.lama:2:5
  x32: 255
  Error: name "x" is already defined in the scope at dup_var_fun.lama:2:5
  x32-legacy: 255
  Error: name "x" is already defined in the scope at dup_var_fun.lama:2:5
  -b: 255
  Error: name "x" is already defined in the scope at dup_var_fun.lama:2:5
  -s: 255
  Error: name "x" is already defined in the scope at dup_var_fun.lama:2:5
  -i: 255
  $ cat > dup_vars.lama <<'EOF'
  > var x = 1;
  > var x = 2;
  > write (x)
  > EOF
  $ compile dup_vars
  Error: name "x" is already defined in the scope at dup_vars.lama:2:5
  x64: 255
  Error: name "x" is already defined in the scope at dup_vars.lama:2:5
  x32: 255
  Error: name "x" is already defined in the scope at dup_vars.lama:2:5
  x32-legacy: 255
  Error: name "x" is already defined in the scope at dup_vars.lama:2:5
  -b: 255
  Error: name "x" is already defined in the scope at dup_vars.lama:2:5
  -s: 255
  Error: name "x" is already defined in the scope at dup_vars.lama:2:5
  -i: 255
  $ cat > dup_funs.lama <<'EOF'
  > fun f () { 1 }
  > fun f () { 2 }
  > write (f ())
  > EOF
  $ compile dup_funs
  Error: name "f" is already defined in the scope at dup_funs.lama:2:5
  x64: 255
  Error: name "f" is already defined in the scope at dup_funs.lama:2:5
  x32: 255
  Error: name "f" is already defined in the scope at dup_funs.lama:2:5
  x32-legacy: 255
  Error: name "f" is already defined in the scope at dup_funs.lama:2:5
  -b: 255
  Error: name "f" is already defined in the scope at dup_funs.lama:2:5
  -s: 255
  Error: name "f" is already defined in the scope at dup_funs.lama:2:5
  -i: 255
  $ cat > dup_params.lama <<'EOF'
  > fun f (x, x) { x }
  > write (f (1, 2))
  > EOF
  $ compile dup_params
  Error: name "x" is already defined in the scope at dup_params.lama:1:11
  x64: 255
  Error: name "x" is already defined in the scope at dup_params.lama:1:11
  x32: 255
  Error: name "x" is already defined in the scope at dup_params.lama:1:11
  x32-legacy: 255
  Error: name "x" is already defined in the scope at dup_params.lama:1:11
  -b: 255
  Error: name "x" is already defined in the scope at dup_params.lama:1:11
  -s: 255
  Error: name "x" is already defined in the scope at dup_params.lama:1:11
  -i: 255
  $ cat > dup_local.lama <<'EOF'
  > fun f () {
  >   var y = 1;
  >   fun y () { 2 }
  >   y
  > }
  > write (1)
  > EOF
  $ compile dup_local
  Error: name "y" is already defined in the scope at dup_local.lama:3:7
  x64: 255
  Error: name "y" is already defined in the scope at dup_local.lama:3:7
  x32: 255
  Error: name "y" is already defined in the scope at dup_local.lama:3:7
  x32-legacy: 255
  Error: name "y" is already defined in the scope at dup_local.lama:3:7
  -b: 255
  Error: name "y" is already defined in the scope at dup_local.lama:3:7
  -s: 255
  Error: name "y" is already defined in the scope at dup_local.lama:3:7
  -i: 255
  $ cat > dup_pattern.lama <<'EOF'
  > write (case [1, 2] of [x, x] -> x esac)
  > EOF
  $ compile dup_pattern
  Error: name "x" is already defined in the scope at dup_pattern.lama:1:27
  x64: 255
  Error: name "x" is already defined in the scope at dup_pattern.lama:1:27
  x32: 255
  Error: name "x" is already defined in the scope at dup_pattern.lama:1:27
  x32-legacy: 255
  Error: name "x" is already defined in the scope at dup_pattern.lama:1:27
  -b: 255
  Error: name "x" is already defined in the scope at dup_pattern.lama:1:27
  -s: 255
  Error: name "x" is already defined in the scope at dup_pattern.lama:1:27
  -i: 255

The compile-time errors in code that never runs are reported too, before the program runs: a call
of a function with a wrong number of arguments, an assignment to a function, an undefined name:

  $ cat > dead_arity.lama <<'EOF'
  > fun f (a) { a }
  > fun g () { fun h (b) { f (b, b) } h }
  > write (1)
  > EOF
  $ compile dead_arity
  Error: function "f" expects 1 argument, 2 given at dead_arity.lama:2:24
  x64: 255
  Error: function "f" expects 1 argument, 2 given at dead_arity.lama:2:24
  x32: 255
  Error: function "f" expects 1 argument, 2 given at dead_arity.lama:2:24
  x32-legacy: 255
  Error: function "f" expects 1 argument, 2 given at dead_arity.lama:2:24
  -b: 255
  Error: function "f" expects 1 argument, 2 given at dead_arity.lama:2:24
  -s: 255
  Error: function "f" expects 1 argument, 2 given at dead_arity.lama:2:24
  -i: 255
  $ cat > dead_assign.lama <<'EOF'
  > fun f () { 1 }
  > write (2);
  > if 0 then f := 5 fi
  > EOF
  $ compile dead_assign
  Error: name "f" does not designate a variable at dead_assign.lama:3:11
  x64: 255
  Error: name "f" does not designate a variable at dead_assign.lama:3:11
  x32: 255
  Error: name "f" does not designate a variable at dead_assign.lama:3:11
  x32-legacy: 255
  Error: name "f" does not designate a variable at dead_assign.lama:3:11
  -b: 255
  Error: name "f" does not designate a variable at dead_assign.lama:3:11
  -s: 255
  Error: name "f" does not designate a variable at dead_assign.lama:3:11
  -i: 255
  $ cat > dead_undefined.lama <<'EOF'
  > write (3);
  > if 0 then write (y) fi
  > EOF
  $ compile dead_undefined
  Error: undefined name "y" at dead_undefined.lama:2:18
  x64: 255
  Error: undefined name "y" at dead_undefined.lama:2:18
  x32: 255
  Error: undefined name "y" at dead_undefined.lama:2:18
  x32-legacy: 255
  Error: undefined name "y" at dead_undefined.lama:2:18
  -b: 255
  Error: undefined name "y" at dead_undefined.lama:2:18
  -s: 255
  Error: undefined name "y" at dead_undefined.lama:2:18
  -i: 255

The interpreters do not link other units: of Std they have only their builtins (read, write,
length, string, compare, and the functions of the built-in infix operators, which a program takes
as values). Any other name of Std or of another unit is undefined there, reported before the
program runs; an external declaration is not supported:

  $ interpret () {
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -s $1.lama < /dev/null; echo "-s: $?"
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -i $1.lama < /dev/null; echo "-i: $?"
  > }

  $ cat > std_fun.lama <<'EOF'
  > write (length ("abc"));
  > printf ("%s\n", string ([1, "a"]))
  > EOF
  $ interpret std_fun
  Error: undefined name "printf" at std_fun.lama:2:1
  -s: 255
  Error: undefined name "printf" at std_fun.lama:2:1
  -i: 255
  $ cat > std_var.lama <<'EOF'
  > write (sysargs.length)
  > EOF
  $ interpret std_var
  Error: undefined name "sysargs" at std_var.lama:1:8
  -s: 255
  Error: undefined name "sysargs" at std_var.lama:1:8
  -i: 255
  $ cat > std_value.lama <<'EOF'
  > var f = hd;
  > write (f ({1}))
  > EOF
  $ interpret std_value
  Error: undefined name "hd" at std_value.lama:1:9
  -s: 255
  Error: undefined name "hd" at std_value.lama:1:9
  -i: 255
  $ cat > external.lama <<'EOF'
  > external fun e ();
  > write (e ())
  > EOF
  $ interpret external
  Error: external names ("e") not supported in evaluation at external.lama:1:14
  -s: 255
  Error: external names ("e") not supported in evaluation at external.lama:1:14
  -i: 255

An external declaration in a local scope is an error in every mode, reported in the same words in the
interpreters as in the compiled modes:

  $ cat > local_external.lama <<'EOF'
  > fun f () { external y; y }
  > f ()
  > EOF
  $ compile local_external
  Error: external/public definitions ("y") not allowed in local scopes at local_external.lama:1:21
  x64: 255
  Error: external/public definitions ("y") not allowed in local scopes at local_external.lama:1:21
  x32: 255
  Error: external/public definitions ("y") not allowed in local scopes at local_external.lama:1:21
  x32-legacy: 255
  Error: external/public definitions ("y") not allowed in local scopes at local_external.lama:1:21
  -b: 255
  Error: external/public definitions ("y") not allowed in local scopes at local_external.lama:1:21
  -s: 255
  Error: external/public definitions ("y") not allowed in local scopes at local_external.lama:1:21
  -i: 255

The compiled program has them:

  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime std_fun.lama -o std_fun && ./std_fun
  3
  [1, "a"]

The builtins of the interpreters take the numbers of the arguments that the interface of the runtime
gives (a call of a closure of one with another number fails, as in the compiled program), so the
interface has to give them, for each builtin:

  $ mkdir old && sed 's/^F,write,1;$/F,write;/' ../../runtime/Std.i > old/Std.i
  $ echo 'write (1)' > one.lama
  $ for m in -s -i; do ../../src/Driver.exe -runtime old $m one.lama; echo "$m: $?"; done
  Error: the interface of the runtime "old/Std.i" gives no number of arguments of "write", which the interpreters need
  -s: 255
  Error: the interface of the runtime "old/Std.i" gives no number of arguments of "write", which the interpreters need
  -i: 255

A failure of the program is reported as the runtime reports it, with its message, after the output
so far, exit code 255 (the interpreters failed with an OCaml exception, exit code 2, or reported an
error and lost the output). Here: the x86-64 code and the interpreters; see interpreters_linux.t for
the VM.

  $ run () {
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime $1.lama -o $1 && ./$1; echo "x64: $?"
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -s $1.lama < /dev/null; echo "-s: $?"
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -i $1.lama < /dev/null; echo "-i: $?"
  > }

An index out of bounds, an element of an integer, an index that is not an integer:

  $ cat > fail_index.lama <<'EOF'
  > var a = [1, 2];
  > write (1);
  > write (a[2])
  > EOF
  $ run fail_index
  1
  *** FAILURE: index 2 out of bounds [0, 2)
  x64: 255
  1
  *** FAILURE: index 2 out of bounds [0, 2)
  -s: 255
  1
  *** FAILURE: index 2 out of bounds [0, 2)
  -i: 255
  $ cat > fail_negative.lama <<'EOF'
  > write (2);
  > write ("ab"[-1])
  > EOF
  $ run fail_negative
  2
  *** FAILURE: index -1 out of bounds [0, 2)
  x64: 255
  2
  *** FAILURE: index -1 out of bounds [0, 2)
  -s: 255
  2
  *** FAILURE: index -1 out of bounds [0, 2)
  -i: 255
  $ cat > fail_elem.lama <<'EOF'
  > var a = 5;
  > write (3);
  > write (a[0])
  > EOF
  $ run fail_elem
  3
  *** FAILURE: boxed value expected in .elem:1
  x64: 255
  3
  *** FAILURE: boxed value expected in .elem:1
  -s: 255
  3
  *** FAILURE: boxed value expected in .elem:1
  -i: 255
  $ cat > fail_elem_index.lama <<'EOF'
  > var a = [1];
  > write (4);
  > write (a["0"])
  > EOF
  $ run fail_elem_index
  4
  *** FAILURE: unboxed value expected in .elem:2
  x64: 255
  4
  *** FAILURE: unboxed value expected in .elem:2
  -s: 255
  4
  *** FAILURE: unboxed value expected in .elem:2
  -i: 255

An assignment of an element out of bounds, or of an element of an integer:

  $ cat > fail_store.lama <<'EOF'
  > var a = [1];
  > write (5);
  > a[1] := 2
  > EOF
  $ run fail_store
  5
  *** FAILURE: index 1 out of bounds [0, 1)
  x64: 255
  5
  *** FAILURE: index 1 out of bounds [0, 1)
  -s: 255
  5
  *** FAILURE: index 1 out of bounds [0, 1)
  -i: 255
  $ cat > fail_store_int.lama <<'EOF'
  > var a = 5;
  > write (6);
  > a[0] := 2
  > EOF
  $ run fail_store_int
  6
  *** FAILURE: boxed value expected in .sta:3
  x64: 255
  6
  *** FAILURE: boxed value expected in .sta:3
  -s: 255
  6
  *** FAILURE: boxed value expected in .sta:3
  -i: 255

An assignment to an element of a closure, whatever the index: its code (element 0 in the compiled
program, which can read the elements of a closure, see below), a captured value, or out of bounds:

  $ cat > fail_store_closure0.lama <<'EOF'
  > fun make (n) { fun () { n } }
  > var f = make (5);
  > write (f ());
  > f[0] := 0
  > EOF
  $ run fail_store_closure0
  5
  *** FAILURE: the elements of a closure can not be assigned
  x64: 255
  5
  *** FAILURE: the elements of a closure can not be assigned
  -s: 255
  5
  *** FAILURE: the elements of a closure can not be assigned
  -i: 255
  $ cat > fail_store_closure1.lama <<'EOF'
  > fun make (n) { fun () { n } }
  > var f = make (5);
  > write (f ());
  > f[1] := 7
  > EOF
  $ run fail_store_closure1
  5
  *** FAILURE: the elements of a closure can not be assigned
  x64: 255
  5
  *** FAILURE: the elements of a closure can not be assigned
  -s: 255
  5
  *** FAILURE: the elements of a closure can not be assigned
  -i: 255
  $ cat > fail_store_closure5.lama <<'EOF'
  > fun make (n) { fun () { n } }
  > var f = make (5);
  > write (f ());
  > f[5] := 7
  > EOF
  $ run fail_store_closure5
  5
  *** FAILURE: the elements of a closure can not be assigned
  x64: 255
  5
  *** FAILURE: the elements of a closure can not be assigned
  -s: 255
  5
  *** FAILURE: the elements of a closure can not be assigned
  -i: 255

The length of an integer, a division and a remainder by zero:

  $ cat > fail_length.lama <<'EOF'
  > write (7);
  > write (length (8))
  > EOF
  $ run fail_length
  7
  *** FAILURE: boxed value expected in .length
  x64: 255
  7
  *** FAILURE: boxed value expected in .length
  -s: 255
  7
  *** FAILURE: boxed value expected in .length
  -i: 255
  $ cat > fail_div.lama <<'EOF'
  > write (8);
  > write (1 / 0)
  > EOF
  $ run fail_div
  8
  *** FAILURE: division by zero
  x64: 255
  8
  *** FAILURE: division by zero
  -s: 255
  8
  *** FAILURE: division by zero
  -i: 255
  $ cat > fail_mod.lama <<'EOF'
  > var z = 0;
  > write (9);
  > write (1 % z)
  > EOF
  $ run fail_mod
  9
  *** FAILURE: division by zero
  x64: 255
  9
  *** FAILURE: division by zero
  -s: 255
  9
  *** FAILURE: division by zero
  -i: 255

compare computes as the function of the runtime: here the values that the legacy x86-32 runtime
computes otherwise, the bounds of the integers of x86-64 and long lists (see ../test144.lama for the
others); and two tags that share their first 10 characters, which the interpreters order by the rest
of their names (the runtime of x86-64 takes only the first 10 characters of a name):

  $ cat > compare.lama <<'EOF'
  > var m = 4611686018427387903, s = "abc", l = {}, k = {}, i;
  > s[2] := 0;
  > for i := 0, i < 100000, i := i + 1 do l := i : l; k := i : k od;
  > write (compare ("ab", "abc"));
  > write (compare ("abc", "ab"));
  > write (compare ("ab", s));
  > write (compare (s, "ab"));
  > write (compare ([1, 5], [1, 2]));
  > write (compare (m, -m - 1));
  > write (compare (-m - 1, m));
  > write (compare (Abcdefghijk, Abcdefghijz));
  > write (compare (l, k));
  > write (compare (l, 1 : k))
  > EOF
  $ run compare
  -99
  99
  -1
  1
  3
  4611686018427387903
  -4611686018427387904
  0
  0
  99998
  x64: 0
  -99
  99
  -1
  1
  3
  4611686018427387903
  -4611686018427387904
  -15
  0
  99998
  -s: 0
  -99
  99
  -1
  1
  3
  4611686018427387903
  -4611686018427387904
  -15
  0
  99998
  -i: 0

A list whose last tail is not {} is shown with "|", here in a match failure:

  $ cat > fail_improper.lama <<'EOF'
  > write (10);
  > case [1 : 2, {1, 2} : 3, A (2 : B, {})] of {} -> 0 esac
  > EOF
  $ run fail_improper
  10
  *** FAILURE: match failure at fail_improper.lama:2:1, value '[{1 | 2}, {{1, 2} | 3}, A ({2 | B}, 0)]'
  x64: 255
  10
  *** FAILURE: match failure at fail_improper.lama:2:1, value '[{1 | 2}, {{1, 2} | 3}, A ({2 | B}, 0)]'
  -s: 255
  10
  *** FAILURE: match failure at fail_improper.lama:2:1, value '[{1 | 2}, {{1, 2} | 3}, A ({2 | B}, 0)]'
  -i: 255

A call of a closure of a builtin with a wrong number of arguments (a direct call is a compile-time
error, see std_arity.t):

  $ cat > fail_builtin.lama <<'EOF'
  > var f = length;
  > write (14);
  > write (f ("a", 2))
  > EOF
  $ run fail_builtin
  14
  *** FAILURE: Function length called with incorrect arguments count. Expected: 1. Actual: 2
  x64: 255
  14
  *** FAILURE: Function length called with incorrect arguments count. Expected: 1. Actual: 2
  -s: 255
  14
  *** FAILURE: Function length called with incorrect arguments count. Expected: 1. Actual: 2
  -i: 255

The compiled program does not check the following, and goes on with a meaningless value (it writes
the address of a string or stores a byte of it into a string, takes the code of a closure as its
first element and counts it in its length); the interpreters, which have no addresses and no code,
fail:

  $ cat > fail_write.lama <<'EOF'
  > write (11);
  > write ("a")
  > EOF
  $ interpret fail_write
  11
  *** FAILURE: unboxed value expected in write
  -s: 255
  11
  *** FAILURE: unboxed value expected in write
  -i: 255
  $ cat > fail_store_string.lama <<'EOF'
  > var s = "ab";
  > write (12);
  > s[0] := "x"
  > EOF
  $ interpret fail_store_string
  12
  *** FAILURE: unboxed value expected in .sta:1
  -s: 255
  12
  *** FAILURE: unboxed value expected in .sta:1
  -i: 255
  $ cat > fail_closure.lama <<'EOF'
  > var f = fun (x) { x };
  > write (12);
  > write (f[0])
  > EOF
  $ interpret fail_closure
  12
  *** FAILURE: the elements of a closure are not available in the interpreters
  -s: 255
  12
  *** FAILURE: the elements of a closure are not available in the interpreters
  -i: 255
  $ cat > fail_closure_length.lama <<'EOF'
  > var f = fun (x) { x };
  > write (13);
  > write (length (f))
  > EOF
  $ interpret fail_closure_length
  13
  *** FAILURE: the length of a closure is not available in the interpreters
  -s: 255
  13
  *** FAILURE: the length of a closure is not available in the interpreters
  -i: 255
