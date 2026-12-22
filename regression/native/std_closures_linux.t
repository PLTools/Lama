The same as std_closures.t, for the VM and the x86-32 code (-32 with the shared runtime,
-m32-legacy with the legacy one), built on Linux only: closures of a function of Std made in
different units are equal, a call of one with a wrong number of arguments fails wherever it was
made. The VM has one entry for the closures of a function of the runtime, which checks the number
of the arguments and names the function in its failure.

  $ R=$(cd ../.. && pwd)
  $ vm () { "$R/src/Driver.exe" -runtime "$R/runtime" -I "$R/runtime" -I . -b "$@"; }
  $ x32 () { "$R/src/Driver.exe" -32 -runtime "$R/runtime/x32" -I "$R/runtime/x32" -I . "$@"; }
  $ legacy () { "$R/src/Driver.exe" -m32-legacy -runtime "$R/runtime32" -I "$R/runtime32" -I . "$@"; }
  $ mkdir vm x32 legacy && for t in vm x32 legacy; do cp *.lama $t; done
  $ cd vm && vm StdClosuresA.lama && vm StdClosuresB.lama && vm std_closures_equal.lama && vm std_closures_fail.lama && cd ..
  $ for t in x32 legacy; do
  >   (cd $t && $t -c StdClosuresA.lama && $t -c StdClosuresB.lama && $t std_closures_equal.lama -o std_closures_equal && $t std_closures_fail.lama -o std_closures_fail)
  > done
  $ run () {
  >   (cd vm && "$R/virtual_machine/lama.exe" std_closures_$1.bc $2); echo "vm: $?"
  >   (cd x32 && ./std_closures_$1 $2); echo "x32: $?"
  >   (cd legacy && ./std_closures_$1 $2); echo "x32-legacy: $?"
  > }
  $ run equal
  same: {1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1}
  different: {0, 0, 0, 0, 0, 0}
  vm: 0
  same: {1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1}
  different: {0, 0, 0, 0, 0, 0}
  x32: 0
  same: {1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1}
  different: {0, 0, 0, 0, 0, 0}
  x32-legacy: 0

A closure called with a wrong number of arguments, made in the program, in StdClosuresA, in
StdClosuresB:

  $ run fail
  2
  2
  *** FAILURE: Function length called with incorrect arguments count. Expected: 1. Actual: 2
  vm: 255
  2
  2
  *** FAILURE: Function length called with incorrect arguments count. Expected: 1. Actual: 2
  x32: 255
  2
  2
  *** FAILURE: Function length called with incorrect arguments count. Expected: 1. Actual: 2
  x32-legacy: 255
  $ run fail a
  2
  2
  *** FAILURE: Function length called with incorrect arguments count. Expected: 1. Actual: 2
  vm: 255
  2
  2
  *** FAILURE: Function length called with incorrect arguments count. Expected: 1. Actual: 2
  x32: 255
  2
  2
  *** FAILURE: Function length called with incorrect arguments count. Expected: 1. Actual: 2
  x32-legacy: 255
  $ run fail "a b"
  2
  2
  *** FAILURE: Function length called with incorrect arguments count. Expected: 1. Actual: 2
  vm: 255
  2
  2
  *** FAILURE: Function length called with incorrect arguments count. Expected: 1. Actual: 2
  x32: 255
  2
  2
  *** FAILURE: Function length called with incorrect arguments count. Expected: 1. Actual: 2
  x32-legacy: 255
  $ run fail "a b c"
  2
  2
  *** FAILURE: Function string called with incorrect arguments count. Expected: 1. Actual: 0
  vm: 255
  2
  2
  *** FAILURE: Function string called with incorrect arguments count. Expected: 1. Actual: 0
  x32: 255
  2
  2
  *** FAILURE: Function string called with incorrect arguments count. Expected: 1. Actual: 0
  x32-legacy: 255
