An integer literal outside the integer range is a compile-time error (the literals at the bounds of
the range are in regression test 115, which runs in every 64-bit mode; see driver_linux.t for
x86-32):

  $ echo 'write (4611686018427387904)' > big.lama
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime big.lama -o big
  Error: integer constant 4611686018427387904 is out of range at big.lama:1:8
  [255]
