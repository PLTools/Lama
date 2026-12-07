Integer constants compiled to native code (the program is in ../, where it runs on the interpreter
and the VM). The macOS linker warning is filtered out, as in frame.t.

  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime ../test115.lama -o test115 2>&1 | sed '/-ld_classic is deprecated/d'
  $ ./test115
  2147483647
  2147483648
  -2147483648
  -2147483649
  4294967297
  3333333333
  2305843009213693951
  2305843009213693952
  4611686018427387903
  -2305843009213693953
  -4611686018427387903
  -4611686018427387904
  1073741839
  2147483662
  -1073741810
  4611686018427387815
  1
  1
  2
  3
  4
  5
  0

An integer literal outside the integer range is a compile-time error:

  $ echo 'write (4611686018427387904)' > big.lama
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime big.lama -o big
  Error: integer constant 4611686018427387904 is out of range at (1, 8)
  [255]
