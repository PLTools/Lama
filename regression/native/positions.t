The positions in the error messages point at the start of a token, not at the end of the token
before it (before the blanks and comments): a failed case or let at its keyword, a failed argument
of a function at its pattern, the other errors at the token they are about. A match failure is
reported the same way in every mode: the output so far, then the failure, exit code 255. Here: the
x86-64 code and the interpreters; see positions_linux.t for the other targets.

  $ for f in err_body err_extfun err_arity err_extvar err_export err_capture; do
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime $f.lama -o $f
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -i $f.lama < /dev/null
  > done
  Error: missing body for the function/infix "h" at err_body.lama:2:1
  Error: missing body for the function/infix "h" at err_body.lama:2:1
  Error: a body for external function "e" can not be specified at err_extfun.lama:2:3
  Error: a body for external function "e" can not be specified at err_extfun.lama:2:3
  Error: infix operator should accept two arguments at err_arity.lama:2:7
  Error: infix operator should accept two arguments at err_arity.lama:2:7
  Error: initial value for an external variable "zz" can not be specified at err_extvar.lama:2:4
  Error: initial value for an external variable "zz" can not be specified at err_extvar.lama:2:4
  Error: redefinition of standard infix operator "+" can not be exported at err_export.lama:1:15
  Error: redefinition of standard infix operator "+" can not be exported at err_export.lama:1:15
  Error: can not capture predefined operator ":=" at err_capture.lama:2:3
  Error: can not capture predefined operator ":=" at err_capture.lama:2:3
  [255]

  $ run () {
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime $1.lama -o $1 && ./$1; echo "x64: $?"
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -s $1.lama < /dev/null; echo "-s: $?"
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -i $1.lama < /dev/null; echo "-i: $?"
  > }

  $ run pos_case
  1
  *** FAILURE: match failure at pos_case.lama:4:1, value '5'
  x64: 255
  1
  *** FAILURE: match failure at pos_case.lama:4:1, value '5'
  -s: 255
  1
  *** FAILURE: match failure at pos_case.lama:4:1, value '5'
  -i: 255
  $ run pos_let
  2
  *** FAILURE: match failure at pos_let.lama:4:3, value '[1, 2]'
  x64: 255
  2
  *** FAILURE: match failure at pos_let.lama:4:3, value '[1, 2]'
  -s: 255
  2
  *** FAILURE: match failure at pos_let.lama:4:3, value '[1, 2]'
  -i: 255
  $ run pos_lambda
  3
  *** FAILURE: match failure at pos_lambda.lama:4:8, value 'B (2)'
  x64: 255
  3
  *** FAILURE: match failure at pos_lambda.lama:4:8, value 'B (2)'
  -s: 255
  3
  *** FAILURE: match failure at pos_lambda.lama:4:8, value 'B (2)'
  -i: 255
  $ run pos_fun
  4
  *** FAILURE: match failure at pos_fun.lama:2:11, value '2'
  x64: 255
  4
  *** FAILURE: match failure at pos_fun.lama:2:11, value '2'
  -s: 255
  4
  *** FAILURE: match failure at pos_fun.lama:2:11, value '2'
  -i: 255
  $ run pos_value
  *** FAILURE: match failure at pos_value.lama:2:1, value '{"abc", [A, B (1)], C}'
  x64: 255
  *** FAILURE: match failure at pos_value.lama:2:1, value '{"abc", [A, B (1)], C}'
  -s: 255
  *** FAILURE: match failure at pos_value.lama:2:1, value '{"abc", [A, B (1)], C}'
  -i: 255
