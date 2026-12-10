Closures, compiled to native code (the programs are in ../, where they run on the interpreter and
the VM). The macOS linker warning is filtered out, as in frame.t.

Closures share state through cells, keep the values that they copy, and capture variables through
the enclosing functions:

  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime ../test113.lama -o test113 2>&1 | sed '/-ld_classic is deprecated/d'
  $ ./test113
  1
  2
  0
  10
  20
  1
  2
  2
  2
  1133
  2133
  3354

Closures nested in functions that are defined in a local scope of the top level:

  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime ../test114.lama -o test114 2>&1 | sed '/-ld_classic is deprecated/d'
  $ ./test114
  5
  0
  1
