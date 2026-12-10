"lazy e" is expanded into the call "makeLazy (fun () {e})", and "syntax (...)" into calls of the
combinators of Ostap (seq, alt, opt, rep, rep0 and the infix operator @@), by their names; the unit
Lazy, or Ostap, is imported implicitly. A definition of the program with such a name (a function or
a variable, at the top level or local, an argument or a name bound by a pattern) is called instead
where it is visible, as it shadows the function of the unit. The program is compiled as it is, but
the compiler warns about it, at the keyword: "Warning: <message> at FILE:LINE:COLUMN" on stderr,
once for each keyword and name, in every mode; the exit code is not changed. Here: x86-64, -b
(compilation only), -s and -i; see implicit_calls_linux.t for the virtual machine and the x86-32
targets.

  $ R=$(cd ../.. && pwd)
  $ lamac () { "$R/src/Driver.exe" -runtime "$R/runtime" -I "$R/runtime" -I "$R/stdlib/x64" "$@"; }

The output of a command, each line marked with its stream, and the exit code:

  $ streams () {
  >   "$@" < /dev/null > out 2> err; echo "exit $?"
  >   sed 's/^/stdout: /' out; sed 's/^/stderr: /' err
  > }
  $ native () { echo "[x64]"; streams lamac $1.lama; streams ./$1; echo "[-b]"; streams lamac -b $1.lama; }
  $ modes () { native $1; for m in -s -i; do echo "[$m]"; streams lamac $m $1.lama; done; }

A function seq of the program at the top level, which "syntax" calls for a sequence, and a variable
alt, which it calls for the alternatives:

  $ native implicit_seq
  [x64]
  exit 0
  stderr: Warning: "syntax" calls the function "seq" of the program, not that of unit Ostap at implicit_seq.lama:10:12
  stderr: Warning: "syntax" calls the variable "alt" of the program, not the function of unit Ostap at implicit_seq.lama:11:12
  exit 0
  stdout: ab, seq called 1 time(s)
  stdout: a
  stdout: no parse
  [-b]
  exit 0
  stderr: Warning: "syntax" calls the function "seq" of the program, not that of unit Ostap at implicit_seq.lama:10:12
  stderr: Warning: "syntax" calls the variable "alt" of the program, not the function of unit Ostap at implicit_seq.lama:11:12

A local function makeLazy, and "lazy" in its scope; another "lazy" out of its scope calls makeLazy
of Lazy, without a warning:

  $ native implicit_lazy
  [x64]
  exit 0
  stderr: Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at implicit_lazy.lama:5:3
  exit 0
  stdout: computing 1
  stdout: forcing
  stdout: 1
  stdout: computing 2
  stdout: 2
  stdout: 2
  [-b]
  exit 0
  stderr: Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at implicit_lazy.lama:5:3

A program without such definitions gets no warning:

  $ native implicit_none
  [x64]
  exit 0
  exit 0
  stdout: Succ (["a", "b"])
  stdout: Succ ({"a", "a", "a"})
  stdout: computing
  stdout: 3
  stdout: 3
  [-b]
  exit 0

The interpreters have no function of Ostap or Lazy: this program has all the functions that "syntax"
and "lazy" call, the operator @@ too, so it runs in every mode:

  $ modes implicit_own
  [x64]
  exit 0
  stderr: Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at implicit_own.lama:9:3
  stderr: Warning: "syntax" calls the variable "alt" of the program, not the function of unit Ostap at implicit_own.lama:11:9
  stderr: Warning: "syntax" calls the function "seq" of the program, not that of unit Ostap at implicit_own.lama:11:9
  stderr: Warning: "syntax" calls the function "infix @@" of the program, not that of unit Ostap at implicit_own.lama:11:9
  exit 0
  stdout: 3
  stdout: 10
  [-b]
  exit 0
  stderr: Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at implicit_own.lama:9:3
  stderr: Warning: "syntax" calls the variable "alt" of the program, not the function of unit Ostap at implicit_own.lama:11:9
  stderr: Warning: "syntax" calls the function "seq" of the program, not that of unit Ostap at implicit_own.lama:11:9
  stderr: Warning: "syntax" calls the function "infix @@" of the program, not that of unit Ostap at implicit_own.lama:11:9
  [-s]
  exit 0
  stdout: 3
  stdout: 10
  stderr: Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at implicit_own.lama:9:3
  stderr: Warning: "syntax" calls the variable "alt" of the program, not the function of unit Ostap at implicit_own.lama:11:9
  stderr: Warning: "syntax" calls the function "seq" of the program, not that of unit Ostap at implicit_own.lama:11:9
  stderr: Warning: "syntax" calls the function "infix @@" of the program, not that of unit Ostap at implicit_own.lama:11:9
  [-i]
  exit 0
  stdout: 3
  stdout: 10
  stderr: Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at implicit_own.lama:9:3
  stderr: Warning: "syntax" calls the variable "alt" of the program, not the function of unit Ostap at implicit_own.lama:11:9
  stderr: Warning: "syntax" calls the function "seq" of the program, not that of unit Ostap at implicit_own.lama:11:9
  stderr: Warning: "syntax" calls the function "infix @@" of the program, not that of unit Ostap at implicit_own.lama:11:9

An argument of a function and the names that a syntax expression binds are visible in the rest of
it, where it calls the combinators:

  $ cat > bound.lama <<'EOF'
  > import Ostap;
  > fun either (alt, a, b) {syntax (a | b)}
  > var a = token ("a"), b = token ("b"), c = token ("c");
  > var p = syntax (seq=a b c),
  >     q = syntax (Pair (rep, _)=$(a @ fun (x) {Pair (x, x)}) b+);
  > EOF
  $ streams lamac -c bound.lama
  exit 0
  stderr: Warning: "syntax" calls the variable "alt" of the program, not the function of unit Ostap at bound.lama:2:25
  stderr: Warning: "syntax" calls the variable "seq" of the program, not the function of unit Ostap at bound.lama:4:9
  stderr: Warning: "syntax" calls the variable "rep" of the program, not the function of unit Ostap at bound.lama:5:9

A definition in the unit Lazy itself (Lazy.lama) at the top level is the function makeLazy of Lazy
for "lazy": no warning there; a local one is not:

  $ mkdir lib
  $ cat > lib/Lazy.lama <<'EOF'
  > fun makeLazy (f) {write (1); f}
  > fun local (x) {
  >   fun makeLazy (f) {write (2); f}
  >   lazy x
  > }
  > write ((lazy 3) ());
  > write (local (4) ())
  > EOF
  $ streams lamac -i lib/Lazy.lama
  exit 0
  stdout: 1
  stdout: 3
  stdout: 2
  stdout: 4
  stderr: Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at Lazy.lama:4:3

A warning is reported once, even if the compiler compiles the expression twice (here the right side
of an assignment to a conditional, once for each branch):

  $ cat > twice.lama <<'EOF'
  > fun makeLazy (f) {f}
  > var x, y, c = 1;
  > if c then x else y fi := lazy 5;
  > write (x ())
  > EOF
  $ streams lamac -i twice.lama
  exit 0
  stdout: 5
  stderr: Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at twice.lama:3:26

A warning does not stop the compilation, an error found after it does; here the warning explains the
error, which is at the keyword too:

  $ cat > arity.lama <<'EOF'
  > fun seq (a) {a}
  > var a = 1, b = 2;
  > syntax (a b)
  > EOF
  $ streams lamac -i arity.lama
  exit 255
  stderr: Warning: "syntax" calls the function "seq" of the program, not that of unit Ostap at arity.lama:3:1
  stderr: Error: function "seq" expects 1 argument, 2 given at arity.lama:3:1

In the interpreters, which have no units, the function that "lazy" or "syntax" calls is an undefined
name, reported at the keyword:

  $ cat > nolazy.lama <<'EOF'
  > var z =
  >   lazy 5;
  > write (1)
  > EOF
  $ cat > nosyntax.lama <<'EOF'
  > var a = 1, b = 2;
  > var p =
  >   syntax (x=a {x} | y=b {y});
  > write (1)
  > EOF
  $ for m in -s -i; do streams lamac $m nolazy.lama; streams lamac $m nosyntax.lama; done
  exit 255
  stderr: Error: undefined name "makeLazy" at nolazy.lama:2:3
  exit 255
  stderr: Error: undefined name "alt" at nosyntax.lama:3:3
  exit 255
  stderr: Error: undefined name "makeLazy" at nolazy.lama:2:3
  exit 255
  stderr: Error: undefined name "alt" at nosyntax.lama:3:3

The units imported implicitly are imported as the others: a public definition of the program can not
have a public name of theirs, which would be defined twice in the program (at link time, or when the
virtual machine loads it):

  $ cat > public.lama <<'EOF'
  > public fun seq (a, b) {a}
  > fun f () {syntax (token ["a"] token ["b"])}
  > write (1)
  > EOF
  $ streams lamac -c public.lama
  exit 255
  stderr: Error: public name "seq" is already defined in unit Ostap at public.lama:1:12
  $ streams lamac -b public.lama
  exit 255
  stderr: Error: public name "seq" is already defined in unit Ostap at public.lama:1:12
  $ streams lamac -i public.lama
  exit 255
  stderr: Error: public name "seq" is already defined in unit Ostap at public.lama:1:12
