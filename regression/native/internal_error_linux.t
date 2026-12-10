An exception that the compiler does not expect is a bug of the compiler, not an error in the program:
the driver reports it on stderr as "Internal compiler error: <exception>", with exit code 2 (an
error in the program has 255). Here the parser runs out of a small stack on an expression nested
deeply, in every mode (Linux only: how the stack overflow of OCaml code is detected depends on the
system).

  $ { printf 'write ('; printf '%3000s' '' | tr ' ' '('; printf 1; printf '%3000s' '' | tr ' ' ')'; echo ')'; } > deep.lama
  $ for m in -i -s -b -c ""; do
  >   (ulimit -s 256; ../../src/Driver.exe -runtime ../../runtime $m deep.lama > out 2> err; echo "$m: $?")
  >   cat out; cat err
  > done
  -i: 2
  Internal compiler error: Stack overflow
  -s: 2
  Internal compiler error: Stack overflow
  -b: 2
  Internal compiler error: Stack overflow
  -c: 2
  Internal compiler error: Stack overflow
  : 2
  Internal compiler error: Stack overflow
