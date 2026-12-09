The same as names.t, for the VM and the x86-32 code (-32 with the shared runtime, -m32-legacy with
the legacy one), built on Linux only (the native compiler makes the interface of the unit,
NamesLib.i):

  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -c NamesLib.lama
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -b NamesLib.lama
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -I . -b names_import.lama
  $ ../../virtual_machine/lama.exe names_import.bc
  1005
  11
  42
  6
  $ ../../src/Driver.exe -32 -runtime ../../runtime/x32 -I ../../runtime/x32 -c NamesLib.lama
  $ ../../src/Driver.exe -32 -runtime ../../runtime/x32 -I ../../runtime/x32 -I . names_import.lama -o names_import
  $ ./names_import
  1005
  11
  42
  6
  $ ../../src/Driver.exe -m32-legacy -runtime ../../runtime32 -I ../../runtime32 -c NamesLib.lama
  $ ../../src/Driver.exe -m32-legacy -runtime ../../runtime32 -I ../../runtime32 -I . names_import.lama -o names_import
  $ ./names_import
  1005
  11
  42
  6
