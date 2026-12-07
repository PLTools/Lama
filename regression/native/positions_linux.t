The same as positions.t, for the targets built on Linux only: the VM, x86-32 with the shared runtime
and with the legacy one. A match failure is reported the same way in every mode.

  $ run () {
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -b $1.lama && ../../virtual_machine/lama.exe $1.bc; echo "vm: $?"
  >   ../../src/Driver.exe -32 -runtime ../../runtime/x32 -I ../../runtime/x32 $1.lama -o $1 && ./$1; echo "x32: $?"
  >   ../../src/Driver.exe -m32-legacy -runtime ../../runtime32 -I ../../runtime32 $1.lama -o $1 && ./$1; echo "x32-legacy: $?"
  > }

  $ run pos_case
  1
  *** FAILURE: match failure at pos_case.lama:4:1, value '5'
  vm: 255
  1
  *** FAILURE: match failure at pos_case.lama:4:1, value '5'
  x32: 255
  1
  *** FAILURE: match failure at pos_case.lama:4:1, value '5'
  x32-legacy: 255
  $ run pos_let
  2
  *** FAILURE: match failure at pos_let.lama:4:3, value '[1, 2]'
  vm: 255
  2
  *** FAILURE: match failure at pos_let.lama:4:3, value '[1, 2]'
  x32: 255
  2
  *** FAILURE: match failure at pos_let.lama:4:3, value '[1, 2]'
  x32-legacy: 255
  $ run pos_lambda
  3
  *** FAILURE: match failure at pos_lambda.lama:4:8, value 'B (2)'
  vm: 255
  3
  *** FAILURE: match failure at pos_lambda.lama:4:8, value 'B (2)'
  x32: 255
  3
  *** FAILURE: match failure at pos_lambda.lama:4:8, value 'B (2)'
  x32-legacy: 255
  $ run pos_fun
  4
  *** FAILURE: match failure at pos_fun.lama:2:11, value '2'
  vm: 255
  4
  *** FAILURE: match failure at pos_fun.lama:2:11, value '2'
  x32: 255
  4
  *** FAILURE: match failure at pos_fun.lama:2:11, value '2'
  x32-legacy: 255
  $ run pos_value
  *** FAILURE: match failure at pos_value.lama:2:1, value '{"abc", [A, B (1)], C}'
  vm: 255
  *** FAILURE: match failure at pos_value.lama:2:1, value '{"abc", [A, B (1)], C}'
  x32: 255
  *** FAILURE: match failure at pos_value.lama:2:1, value '{"abc", [A, B (1)], C}'
  x32-legacy: 255
