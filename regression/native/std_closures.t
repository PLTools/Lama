Closures of a function of Std made in different units are equal, as those of a function of Lama:
"=" gives 1 and compare gives 0 (the program and two units it imports make them). Every unit that
makes such a closure has the entry that checks the number of the arguments (see std_arity.t), and
the program uses one of them. Closures of different functions are not equal. The interpreters run
one unit only.

  $ c () { ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -I . "$@"; }
  $ c -c StdClosuresA.lama && c -c StdClosuresB.lama
  $ c std_closures_equal.lama -o std_closures_equal && ./std_closures_equal
  same: {1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1}
  different: {0, 0, 0, 0, 0, 0}

A closure called with a wrong number of arguments fails, wherever it was made: in the program (with
no arguments), in StdClosuresA (with one), in StdClosuresB (with two or more), also the closure of
string, which takes its arguments as an array in the runtime:

  $ c std_closures_fail.lama -o std_closures_fail
  $ ./std_closures_fail
  2
  2
  *** FAILURE: Function length called with incorrect arguments count. Expected: 1. Actual: 2
  [255]
  $ ./std_closures_fail a
  2
  2
  *** FAILURE: Function length called with incorrect arguments count. Expected: 1. Actual: 2
  [255]
  $ ./std_closures_fail a b
  2
  2
  *** FAILURE: Function length called with incorrect arguments count. Expected: 1. Actual: 2
  [255]
  $ ./std_closures_fail a b c
  2
  2
  *** FAILURE: Function string called with incorrect arguments count. Expected: 1. Actual: 0
  [255]
