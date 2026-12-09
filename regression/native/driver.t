The diagnostics of the driver. Every error that stops it, in the program or not, is printed on
stderr as "Error: <message>", followed by " at FILE:LINE:COLUMN" if it has a position, and the exit
code is 255. FILE is the base name of the source file, as in the run-time failures ("match failure
at FILE:LINE:COLUMN"), or the other file the error is in. -h and -v print on stdout and exit with 0.
Here: x86-64, -c, -b (compilation only), -s and -i; see driver_linux.t for the targets built on
Linux only.

  $ R=$(cd ../.. && pwd)
  $ lamac () { "$R/src/Driver.exe" -runtime "$R/runtime" -I "$R/runtime" "$@"; }

The output of the driver, each line marked with its stream, and the exit code:

  $ streams () {
  >   lamac "$@" < /dev/null > out 2> err; echo "exit $?"
  >   sed 's/^/stdout: /' out; sed 's/^/stderr: /' err
  > }
  $ modes () { for m in "" -c -b -s -i; do echo "[$m]"; streams $m "$@"; done; }

A syntax error, in a source file in another directory:

  $ mkdir src
  $ cat > src/parse.lama <<'EOF'
  > var x = 1;
  > write (x - - )
  > EOF
  $ modes src/parse.lama
  []
  exit 255
  stderr: Error: "(" expected at parse.lama:2:14
  [-c]
  exit 255
  stderr: Error: "(" expected at parse.lama:2:14
  [-b]
  exit 255
  stderr: Error: "(" expected at parse.lama:2:14
  [-s]
  exit 255
  stderr: Error: "(" expected at parse.lama:2:14
  [-i]
  exit 255
  stderr: Error: "(" expected at parse.lama:2:14

An error found when the program is compiled (or interpreted), after it is parsed:

  $ cat > src/name.lama <<'EOF'
  > var x = 1;
  > write (y)
  > EOF
  $ modes src/name.lama
  []
  exit 255
  stderr: Error: undefined name "y" at name.lama:2:8
  [-c]
  exit 255
  stderr: Error: undefined name "y" at name.lama:2:8
  [-b]
  exit 255
  stderr: Error: undefined name "y" at name.lama:2:8
  [-s]
  exit 255
  stderr: Error: undefined name "y" at name.lama:2:8
  [-i]
  exit 255
  stderr: Error: undefined name "y" at name.lama:2:8

An error found when the program is parsed (at the ";" where the body should be):

  $ cat > src/body.lama <<'EOF'
  > var x = 1;
  > fun f (a);
  > f (x)
  > EOF
  $ modes src/body.lama
  []
  exit 255
  stderr: Error: missing body for the function/infix "f" at body.lama:2:10
  [-c]
  exit 255
  stderr: Error: missing body for the function/infix "f" at body.lama:2:10
  [-b]
  exit 255
  stderr: Error: missing body for the function/infix "f" at body.lama:2:10
  [-s]
  exit 255
  stderr: Error: missing body for the function/infix "f" at body.lama:2:10
  [-i]
  exit 255
  stderr: Error: missing body for the function/infix "f" at body.lama:2:10

An error in the interface file of an imported unit is reported in that file, named as the compiler
found it in the search path:

  $ mkdir lib
  $ cat > lib/Foo.i <<'EOF'
  > I,Std;
  > F,foo;
  > V,x
  > F,bar;
  > EOF
  $ cat > imp.lama <<'EOF'
  > import Foo;
  > foo (1)
  > EOF
  $ modes -I lib imp.lama
  []
  exit 255
  stderr: Error: malformed interface file: ";" expected at lib/Foo.i:4:1
  [-c]
  exit 255
  stderr: Error: malformed interface file: ";" expected at lib/Foo.i:4:1
  [-b]
  exit 255
  stderr: Error: malformed interface file: ";" expected at lib/Foo.i:4:1
  [-s]
  exit 255
  stderr: Error: malformed interface file: ";" expected at lib/Foo.i:4:1
  [-i]
  exit 255
  stderr: Error: malformed interface file: ";" expected at lib/Foo.i:4:1

An error without a position:

  $ cat > nofoo.lama <<'EOF'
  > import NoSuchUnit;
  > 1
  > EOF
  $ streams nofoo.lama
  exit 255
  stderr: Error: could not find an interface file for import "NoSuchUnit"

A missing source file, a directory, a source file whose name does not end in ".lama", or is only
".lama":

  $ modes nonexist.lama
  []
  exit 255
  stderr: Error: nonexist.lama: No such file or directory
  [-c]
  exit 255
  stderr: Error: nonexist.lama: No such file or directory
  [-b]
  exit 255
  stderr: Error: nonexist.lama: No such file or directory
  [-s]
  exit 255
  stderr: Error: nonexist.lama: No such file or directory
  [-i]
  exit 255
  stderr: Error: nonexist.lama: No such file or directory
  $ mkdir dir.lama
  $ streams dir.lama
  exit 255
  stderr: Error: dir.lama: Is a directory
  $ cat > ok.txt <<'EOF'
  > write (1)
  > EOF
  $ modes ok.txt
  []
  exit 255
  stderr: Error: the name of the source file "ok.txt" is not of the form <name>.lama
  [-c]
  exit 255
  stderr: Error: the name of the source file "ok.txt" is not of the form <name>.lama
  [-b]
  exit 255
  stderr: Error: the name of the source file "ok.txt" is not of the form <name>.lama
  [-s]
  exit 255
  stderr: Error: the name of the source file "ok.txt" is not of the form <name>.lama
  [-i]
  exit 255
  stderr: Error: the name of the source file "ok.txt" is not of the form <name>.lama
  $ cp ok.txt .lama
  $ streams -i .lama
  exit 255
  stderr: Error: the name of the source file ".lama" is not of the form <name>.lama

An output file that can not be written (here, a directory has its name):

  $ cp ok.txt ok.lama
  $ mkdir ok.s
  $ streams ok.lama
  exit 255
  stderr: Error: ok.s: Is a directory

Errors in the command line; -dsrc is not an option:

  $ streams
  exit 255
  stderr: Error: Input file not specified
  $ streams -dsrc -i ok.lama
  exit 255
  stderr: Error: Invalid command line specifier ('-dsrc')
  $ streams -i -s ok.lama
  exit 255
  stderr: Error: Extra compilation mode specifier

-o is ignored outside the default mode, with a warning on stderr:

  $ streams -i -o out.exe ok.lama
  exit 0
  stdout: 1
  stderr: Output file option ignored in this mode.

-h and -v print the help and the version on stdout and exit with 0; with a source file, the driver
then goes on with it:

  $ lamac -h > out 2> err; echo "exit $?"; head -2 out; cat err
  exit 0
  Lama compiler. (C) JetBrains Research, 2017-2024.
  Usage: lamac <options> <input file>
  $ grep -e -dsrc out || echo "no -dsrc"
  no -dsrc
  $ lamac -v > out 2> err; echo "exit $?"; grep -c '^Version ' out; cat err
  exit 0
  1
  $ lamac -v -i ok.lama < /dev/null | sed 1d
  1
