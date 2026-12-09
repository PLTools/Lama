The warnings about "lazy" and "syntax" which call a definition of the program instead of a function
of Lazy or Ostap (see implicit_calls.t), in the targets built on Linux only: the virtual machine
(which runs the bytecode compiled with -b), x86-32 and x86-32 with the legacy runtime. The programs
run as they did before the warnings.

  $ R=$(cd ../.. && pwd)

The output of a command, each line marked with its stream, and the exit code:

  $ streams () {
  >   "$@" < /dev/null > out 2> err; echo "exit $?"
  >   sed 's/^/stdout: /' out; sed 's/^/stderr: /' err
  > }
  $ targets () {
  >   echo "[-b, vm]"
  >   streams "$R/src/Driver.exe" -runtime "$R/runtime" -I "$R/runtime" -I "$R/stdlib/x64" -b $1.lama
  >   streams "$R/virtual_machine/lama.exe" -I "$R/stdlib/x64" $1.bc
  >   echo "[x32]"
  >   streams "$R/src/Driver.exe" -32 -runtime "$R/runtime/x32" -I "$R/runtime/x32" -I "$R/stdlib/x32" $1.lama -o $1
  >   streams ./$1
  >   echo "[x32-legacy]"
  >   streams "$R/src/Driver.exe" -m32-legacy -runtime "$R/runtime32" -I "$R/runtime32" -I "$R/stdlib/x32-legacy" $1.lama -o $1
  >   streams ./$1
  > }

A function seq of the program at the top level and a variable alt:

  $ targets implicit_seq
  [-b, vm]
  exit 0
  stderr: Warning: "syntax" calls the function "seq" of the program, not that of unit Ostap at implicit_seq.lama:10:12
  stderr: Warning: "syntax" calls the variable "alt" of the program, not the function of unit Ostap at implicit_seq.lama:11:12
  exit 0
  stdout: ab, seq called 1 time(s)
  stdout: a
  stdout: no parse
  [x32]
  exit 0
  stderr: Warning: "syntax" calls the function "seq" of the program, not that of unit Ostap at implicit_seq.lama:10:12
  stderr: Warning: "syntax" calls the variable "alt" of the program, not the function of unit Ostap at implicit_seq.lama:11:12
  exit 0
  stdout: ab, seq called 1 time(s)
  stdout: a
  stdout: no parse
  [x32-legacy]
  exit 0
  stderr: Warning: "syntax" calls the function "seq" of the program, not that of unit Ostap at implicit_seq.lama:10:12
  stderr: Warning: "syntax" calls the variable "alt" of the program, not the function of unit Ostap at implicit_seq.lama:11:12
  exit 0
  stdout: ab, seq called 1 time(s)
  stdout: a
  stdout: no parse

A local function makeLazy, with "lazy" in its scope and another one out of it:

  $ targets implicit_lazy
  [-b, vm]
  exit 0
  stderr: Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at implicit_lazy.lama:5:3
  exit 0
  stdout: computing 1
  stdout: forcing
  stdout: 1
  stdout: computing 2
  stdout: 2
  stdout: 2
  [x32]
  exit 0
  stderr: Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at implicit_lazy.lama:5:3
  exit 0
  stdout: computing 1
  stdout: forcing
  stdout: 1
  stdout: computing 2
  stdout: 2
  stdout: 2
  [x32-legacy]
  exit 0
  stderr: Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at implicit_lazy.lama:5:3
  exit 0
  stdout: computing 1
  stdout: forcing
  stdout: 1
  stdout: computing 2
  stdout: 2
  stdout: 2

A program without such definitions:

  $ targets implicit_none
  [-b, vm]
  exit 0
  exit 0
  stdout: Succ (["a", "b"])
  stdout: Succ ({"a", "a", "a"})
  stdout: computing
  stdout: 3
  stdout: 3
  [x32]
  exit 0
  exit 0
  stdout: Succ (["a", "b"])
  stdout: Succ ({"a", "a", "a"})
  stdout: computing
  stdout: 3
  stdout: 3
  [x32-legacy]
  exit 0
  exit 0
  stdout: Succ (["a", "b"])
  stdout: Succ ({"a", "a", "a"})
  stdout: computing
  stdout: 3
  stdout: 3

A program with all the functions that "syntax" and "lazy" call:

  $ targets implicit_own
  [-b, vm]
  exit 0
  stderr: Warning: "syntax" calls the variable "alt" of the program, not the function of unit Ostap at implicit_own.lama:11:9
  stderr: Warning: "syntax" calls the function "seq" of the program, not that of unit Ostap at implicit_own.lama:11:9
  stderr: Warning: "syntax" calls the function "infix @@" of the program, not that of unit Ostap at implicit_own.lama:11:9
  stderr: Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at implicit_own.lama:9:3
  exit 0
  stdout: 3
  stdout: 10
  [x32]
  exit 0
  stderr: Warning: "syntax" calls the variable "alt" of the program, not the function of unit Ostap at implicit_own.lama:11:9
  stderr: Warning: "syntax" calls the function "seq" of the program, not that of unit Ostap at implicit_own.lama:11:9
  stderr: Warning: "syntax" calls the function "infix @@" of the program, not that of unit Ostap at implicit_own.lama:11:9
  stderr: Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at implicit_own.lama:9:3
  exit 0
  stdout: 3
  stdout: 10
  [x32-legacy]
  exit 0
  stderr: Warning: "syntax" calls the variable "alt" of the program, not the function of unit Ostap at implicit_own.lama:11:9
  stderr: Warning: "syntax" calls the function "seq" of the program, not that of unit Ostap at implicit_own.lama:11:9
  stderr: Warning: "syntax" calls the function "infix @@" of the program, not that of unit Ostap at implicit_own.lama:11:9
  stderr: Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at implicit_own.lama:9:3
  exit 0
  stdout: 3
  stdout: 10
