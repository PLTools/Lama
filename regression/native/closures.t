Closures, compiled to native code (the programs are in ../, where they run on the interpreter and
the VM).

A nested function sees the assignments its parent makes to a variable both of them capture:

  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime ../test113.lama -o test113
  $ ./test113
  1
  2
  0
  10
  20
  1132
  2132
  1353

Closures nested in functions that are defined in a local scope of the top level:

  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime ../test114.lama -o test114
  $ ./test114
  5
  0
  1
