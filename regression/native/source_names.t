The messages name a definition as the source does: a quote in an identifier, which the compiler
maps to "$" inside, an infix operator ("infix +++") and a function of a local scope (see test166 for
a closure called with a wrong number of arguments in every mode). The errors are the same in every
mode:

  $ lamac () { ../../src/Driver.exe -runtime ../../runtime "$@"; }
  $ all () { for m in -i -s -b -c; do lamac $m $1.lama; echo "$m: $?"; done; }
  $ cat > undefined.lama <<'EOF'
  > write (x')
  > EOF
  $ all undefined
  Error: undefined name "x'" at undefined.lama:1:8
  -i: 255
  Error: undefined name "x'" at undefined.lama:1:8
  -s: 255
  Error: undefined name "x'" at undefined.lama:1:8
  -b: 255
  Error: undefined name "x'" at undefined.lama:1:8
  -c: 255
  $ cat > assign.lama <<'EOF'
  > fun f' (x) { x }
  > f' := 1
  > EOF
  $ all assign
  Error: name "f'" does not designate a variable at assign.lama:2:1
  -i: 255
  Error: name "f'" does not designate a variable at assign.lama:2:1
  -s: 255
  Error: name "f'" does not designate a variable at assign.lama:2:1
  -b: 255
  Error: name "f'" does not designate a variable at assign.lama:2:1
  -c: 255
  $ cat > direct.lama <<'EOF'
  > fun g' (x) { x }
  > g' (1, 2)
  > EOF
  $ all direct
  Error: function "g'" expects 1 argument, 2 given at direct.lama:2:1
  -i: 255
  Error: function "g'" expects 1 argument, 2 given at direct.lama:2:1
  -s: 255
  Error: function "g'" expects 1 argument, 2 given at direct.lama:2:1
  -b: 255
  Error: function "g'" expects 1 argument, 2 given at direct.lama:2:1
  -c: 255
  $ cat > twice.lama <<'EOF'
  > var a', a';
  > write (1)
  > EOF
  $ all twice
  Error: name "a'" is already defined in the scope at twice.lama:1:9
  -i: 255
  Error: name "a'" is already defined in the scope at twice.lama:1:9
  -s: 255
  Error: name "a'" is already defined in the scope at twice.lama:1:9
  -b: 255
  Error: name "a'" is already defined in the scope at twice.lama:1:9
  -c: 255
  $ cat > extinit.lama <<'EOF'
  > external x' = 1;
  > write (1)
  > EOF
  $ all extinit
  Error: initial value for an external variable "x'" can not be specified at extinit.lama:1:10
  -i: 255
  Error: initial value for an external variable "x'" can not be specified at extinit.lama:1:10
  -s: 255
  Error: initial value for an external variable "x'" can not be specified at extinit.lama:1:10
  -b: 255
  Error: initial value for an external variable "x'" can not be specified at extinit.lama:1:10
  -c: 255
  $ cat > nobody.lama <<'EOF'
  > fun h' (x);
  > write (1)
  > EOF
  $ all nobody
  Error: missing body for the function/infix "h'" at nobody.lama:1:11
  -i: 255
  Error: missing body for the function/infix "h'" at nobody.lama:1:11
  -s: 255
  Error: missing body for the function/infix "h'" at nobody.lama:1:11
  -b: 255
  Error: missing body for the function/infix "h'" at nobody.lama:1:11
  -c: 255
  $ cat > local.lama <<'EOF'
  > fun k () {
  >   public fun y' () { 1 }
  >   1
  > }
  > write (1)
  > EOF
  $ all local
  Error: external/public definitions ("y'") not allowed in local scopes at local.lama:2:14
  -i: 255
  Error: external/public definitions ("y'") not allowed in local scopes at local.lama:2:14
  -s: 255
  Error: external/public definitions ("y'") not allowed in local scopes at local.lama:2:14
  -b: 255
  Error: external/public definitions ("y'") not allowed in local scopes at local.lama:2:14
  -c: 255

The interpreters do not link other units:

  $ cat > external.lama <<'EOF'
  > external x';
  > write (x')
  > EOF
  $ lamac -i external.lama
  Error: external names ("x'") not supported in evaluation at external.lama:1:10
  [255]
  $ lamac -s external.lama
  Error: external names ("x'") not supported in evaluation at external.lama:1:10
  [255]

A public name of an imported unit:

  $ mkdir u && cat > u/U.lama <<'EOF'
  > public fun foo' () { 1 }
  > EOF
  $ (cd u && ../../../src/Driver.exe -runtime ../../../runtime -c U.lama)
  $ cat > public.lama <<'EOF'
  > import U;
  > public fun foo' () { 2 }
  > write (foo' ())
  > EOF
  $ lamac -I u -c public.lama
  Error: public name "foo'" is already defined in unit U at public.lama:2:12
  [255]

A closure of an infix operator, of the program (also in a local scope) or of the runtime, called with
a wrong number of arguments (the program reads which one):

  $ cat > infixes.lama <<'EOF'
  > fun outer () {
  >   infixl +++ before + (a, b) { a + b }
  >   fun inner' (x) { x }
  >   var p = infix +++, q = inner';
  >   write (q (p (1, 2)));
  >   p (1)
  > }
  > infixl *** before * (a, b) { a * b }
  > var c = infix :, t = infix ***;
  > case read () of
  >   1 -> outer ()
  > | 2 -> write (t (2, 3)); t (4)
  > | _ -> c (1)
  > esac
  > EOF
  $ lamac infixes.lama -o infixes
  $ for n in 1 2 3; do echo $n | ./infixes; echo "x64: $?"; done
   > 3
  *** FAILURE: Function infix +++ called with incorrect arguments count. Expected: 2. Actual: 1
  x64: 255
   > 6
  *** FAILURE: Function infix *** called with incorrect arguments count. Expected: 2. Actual: 1
  x64: 255
   > *** FAILURE: Function infix : called with incorrect arguments count. Expected: 2. Actual: 1
  x64: 255
  $ for m in -i -s; do for n in 1 2 3; do echo $n | lamac $m infixes.lama; echo "$m: $?"; done; done
   > 3
  *** FAILURE: Function infix +++ called with incorrect arguments count. Expected: 2. Actual: 1
  -i: 255
   > 6
  *** FAILURE: Function infix *** called with incorrect arguments count. Expected: 2. Actual: 1
  -i: 255
   > *** FAILURE: Function infix : called with incorrect arguments count. Expected: 2. Actual: 1
  -i: 255
   > 3
  *** FAILURE: Function infix +++ called with incorrect arguments count. Expected: 2. Actual: 1
  -s: 255
   > 6
  *** FAILURE: Function infix *** called with incorrect arguments count. Expected: 2. Actual: 1
  -s: 255
   > *** FAILURE: Function infix : called with incorrect arguments count. Expected: 2. Actual: 1
  -s: 255
