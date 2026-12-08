A closure gets copies of the variables that it captures, so a function can not assign a variable
that it captures from an enclosing function: that is an error for every target, reported at the
variable. The compiler reports it before linking, so the x86-32 targets need no runtime of their own
here; the interpreter (-i) reports it before the program runs.

An argument of the enclosing function, assigned in a nested function:

  $ cat > argument.lama <<'EOF'
  > fun counter (n) {
  >   fun step () { n := n + 1; n }
  >   step
  > }
  > write (counter (0) ())
  > EOF
  $ ../../src/Driver.exe -i -runtime ../../runtime -I ../../runtime argument.lama < /dev/null
  Error: the variable "n" is captured by the function and can not be assigned in it at argument.lama:2:17
  [255]
  $ ../../src/Driver.exe -s -runtime ../../runtime -I ../../runtime argument.lama < /dev/null
  Error: the variable "n" is captured by the function and can not be assigned in it at argument.lama:2:17
  [255]
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -b argument.lama
  Error: the variable "n" is captured by the function and can not be assigned in it at argument.lama:2:17
  [255]
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime argument.lama -o argument
  Error: the variable "n" is captured by the function and can not be assigned in it at argument.lama:2:17
  [255]
  $ ../../src/Driver.exe -32 -runtime ../../runtime -I ../../runtime argument.lama -o argument
  Error: the variable "n" is captured by the function and can not be assigned in it at argument.lama:2:17
  [255]
  $ ../../src/Driver.exe -m32-legacy -runtime ../../runtime -I ../../runtime argument.lama -o argument
  Error: the variable "n" is captured by the function and can not be assigned in it at argument.lama:2:17
  [255]

A local variable of the enclosing function, assigned in a lambda:

  $ cat > local.lama <<'EOF'
  > fun f () {
  >   var x = 0;
  >   (fun () { x := 1 }) ();
  >   x
  > }
  > write (f ())
  > EOF
  $ ../../src/Driver.exe -i -runtime ../../runtime -I ../../runtime local.lama < /dev/null
  Error: the variable "x" is captured by the function and can not be assigned in it at local.lama:3:13
  [255]
  $ ../../src/Driver.exe -s -runtime ../../runtime -I ../../runtime local.lama < /dev/null
  Error: the variable "x" is captured by the function and can not be assigned in it at local.lama:3:13
  [255]
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -b local.lama
  Error: the variable "x" is captured by the function and can not be assigned in it at local.lama:3:13
  [255]
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime local.lama -o local
  Error: the variable "x" is captured by the function and can not be assigned in it at local.lama:3:13
  [255]
  $ ../../src/Driver.exe -32 -runtime ../../runtime -I ../../runtime local.lama -o local
  Error: the variable "x" is captured by the function and can not be assigned in it at local.lama:3:13
  [255]
  $ ../../src/Driver.exe -m32-legacy -runtime ../../runtime -I ../../runtime local.lama -o local
  Error: the variable "x" is captured by the function and can not be assigned in it at local.lama:3:13
  [255]

A variable captured through an enclosing function, assigned two levels below the function that
defines it:

  $ cat > nested.lama <<'EOF'
  > fun f (x) {
  >   fun g () {
  >     fun h () {
  >       x := x + 1
  >     }
  >     h ()
  >   }
  >   g ()
  > }
  > write (f (1))
  > EOF
  $ ../../src/Driver.exe -i -runtime ../../runtime -I ../../runtime nested.lama < /dev/null
  Error: the variable "x" is captured by the function and can not be assigned in it at nested.lama:4:7
  [255]
  $ ../../src/Driver.exe -s -runtime ../../runtime -I ../../runtime nested.lama < /dev/null
  Error: the variable "x" is captured by the function and can not be assigned in it at nested.lama:4:7
  [255]
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -b nested.lama
  Error: the variable "x" is captured by the function and can not be assigned in it at nested.lama:4:7
  [255]
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime nested.lama -o nested
  Error: the variable "x" is captured by the function and can not be assigned in it at nested.lama:4:7
  [255]
  $ ../../src/Driver.exe -32 -runtime ../../runtime -I ../../runtime nested.lama -o nested
  Error: the variable "x" is captured by the function and can not be assigned in it at nested.lama:4:7
  [255]
  $ ../../src/Driver.exe -m32-legacy -runtime ../../runtime -I ../../runtime nested.lama -o nested
  Error: the variable "x" is captured by the function and can not be assigned in it at nested.lama:4:7
  [255]

A captured variable in a reference which is an "if", assigned in a lambda:

  $ cat > indirect.lama <<'EOF'
  > fun f () {
  >   var n = 0, m = 0;
  >   fun (k) { if k then n else m fi := 1 }
  > }
  > f () (1)
  > EOF
  $ ../../src/Driver.exe -i -runtime ../../runtime -I ../../runtime indirect.lama < /dev/null
  Error: the variable "n" is captured by the function and can not be assigned in it at indirect.lama:3:23
  [255]
  $ ../../src/Driver.exe -s -runtime ../../runtime -I ../../runtime indirect.lama < /dev/null
  Error: the variable "n" is captured by the function and can not be assigned in it at indirect.lama:3:23
  [255]
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -b indirect.lama
  Error: the variable "n" is captured by the function and can not be assigned in it at indirect.lama:3:23
  [255]
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime indirect.lama -o indirect
  Error: the variable "n" is captured by the function and can not be assigned in it at indirect.lama:3:23
  [255]
  $ ../../src/Driver.exe -32 -runtime ../../runtime -I ../../runtime indirect.lama -o indirect
  Error: the variable "n" is captured by the function and can not be assigned in it at indirect.lama:3:23
  [255]
  $ ../../src/Driver.exe -m32-legacy -runtime ../../runtime -I ../../runtime indirect.lama -o indirect
  Error: the variable "n" is captured by the function and can not be assigned in it at indirect.lama:3:23
  [255]

A name of a pattern, assigned in a lambda:

  $ cat > pattern.lama <<'EOF'
  > case [1, 2] of
  >   [a, b] -> write ((fun () { b := a; b }) ())
  > esac
  > EOF
  $ ../../src/Driver.exe -i -runtime ../../runtime -I ../../runtime pattern.lama < /dev/null
  Error: the variable "b" is captured by the function and can not be assigned in it at pattern.lama:2:30
  [255]
  $ ../../src/Driver.exe -s -runtime ../../runtime -I ../../runtime pattern.lama < /dev/null
  Error: the variable "b" is captured by the function and can not be assigned in it at pattern.lama:2:30
  [255]
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -b pattern.lama
  Error: the variable "b" is captured by the function and can not be assigned in it at pattern.lama:2:30
  [255]
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime pattern.lama -o pattern
  Error: the variable "b" is captured by the function and can not be assigned in it at pattern.lama:2:30
  [255]
  $ ../../src/Driver.exe -32 -runtime ../../runtime -I ../../runtime pattern.lama -o pattern
  Error: the variable "b" is captured by the function and can not be assigned in it at pattern.lama:2:30
  [255]
  $ ../../src/Driver.exe -m32-legacy -runtime ../../runtime -I ../../runtime pattern.lama -o pattern
  Error: the variable "b" is captured by the function and can not be assigned in it at pattern.lama:2:30
  [255]

A variable of a local scope of the top level (not a global one), assigned in a function:

  $ cat > toplocal.lama <<'EOF'
  > if true then
  >   var x = 5;
  >   fun f () { x := 6 }
  >   f ();
  >   write (x)
  > fi
  > EOF
  $ ../../src/Driver.exe -i -runtime ../../runtime -I ../../runtime toplocal.lama < /dev/null
  Error: the variable "x" is captured by the function and can not be assigned in it at toplocal.lama:3:14
  [255]
  $ ../../src/Driver.exe -s -runtime ../../runtime -I ../../runtime toplocal.lama < /dev/null
  Error: the variable "x" is captured by the function and can not be assigned in it at toplocal.lama:3:14
  [255]
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -b toplocal.lama
  Error: the variable "x" is captured by the function and can not be assigned in it at toplocal.lama:3:14
  [255]
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime toplocal.lama -o toplocal
  Error: the variable "x" is captured by the function and can not be assigned in it at toplocal.lama:3:14
  [255]
  $ ../../src/Driver.exe -32 -runtime ../../runtime -I ../../runtime toplocal.lama -o toplocal
  Error: the variable "x" is captured by the function and can not be assigned in it at toplocal.lama:3:14
  [255]
  $ ../../src/Driver.exe -m32-legacy -runtime ../../runtime -I ../../runtime toplocal.lama -o toplocal
  Error: the variable "x" is captured by the function and can not be assigned in it at toplocal.lama:3:14
  [255]
