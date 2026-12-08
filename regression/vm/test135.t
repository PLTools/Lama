  $ ../../src/Driver.exe -runtime ../../runtime -I ../../stdlib/x64 -b ../test135.lama
  $ ../../virtual_machine/lama.exe test135.bc < ../test135.input
   > 5
   > -4611686018427387904
   > *** FAILURE: read: integer 99999999999999999999 is out of range
  [255]
