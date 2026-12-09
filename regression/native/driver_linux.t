The same as driver.t, for the targets built on Linux only: x86-32 with the shared runtime and with
the legacy one. Every error that stops the driver is printed on stderr as "Error: <message>",
followed by " at FILE:LINE:COLUMN" if it has a position, and the exit code is 255.

  $ R=$(cd ../.. && pwd)
  $ x32 () { "$R/src/Driver.exe" -32 -runtime "$R/runtime/x32" -I "$R/runtime/x32" "$@"; }
  $ legacy () { "$R/src/Driver.exe" -m32-legacy -runtime "$R/runtime32" -I "$R/runtime32" "$@"; }

The output of the driver, each line marked with its stream, and the exit code:

  $ streams () {
  >   "$@" < /dev/null > out 2> err; echo "exit $?"
  >   sed 's/^/stdout: /' out; sed 's/^/stderr: /' err
  > }
  $ targets () { for t in x32 legacy; do echo "[$t]"; streams $t "$@"; done; }

A syntax error, and an error found after the program is parsed:

  $ mkdir src
  $ cat > src/parse.lama <<'EOF'
  > var x = 1;
  > write (x - - )
  > EOF
  $ targets src/parse.lama
  [x32]
  exit 255
  stderr: Error: "(" expected at parse.lama:2:14
  [legacy]
  exit 255
  stderr: Error: "(" expected at parse.lama:2:14
  $ cat > src/name.lama <<'EOF'
  > var x = 1;
  > write (y)
  > EOF
  $ targets src/name.lama
  [x32]
  exit 255
  stderr: Error: undefined name "y" at name.lama:2:8
  [legacy]
  exit 255
  stderr: Error: undefined name "y" at name.lama:2:8
  $ targets -c src/name.lama
  [x32]
  exit 255
  stderr: Error: undefined name "y" at name.lama:2:8
  [legacy]
  exit 255
  stderr: Error: undefined name "y" at name.lama:2:8

An integer literal out of the 31-bit range of x86-32, reported at its digits, as for x86-64 (see
constants.t); the sign does not matter, so the minimal integer has to be computed, as on x86-64,
wherever it is (it used to be accepted alone and rejected elsewhere, without a position), also in a
pattern:

  $ cat > big.lama <<'EOF'
  > write (1073741824)
  > EOF
  $ targets big.lama
  [x32]
  exit 255
  stderr: Error: integer constant 1073741824 is out of range at big.lama:1:8
  [legacy]
  exit 255
  stderr: Error: integer constant 1073741824 is out of range at big.lama:1:8
  $ for e in '-1073741824' '-1073741824 + 1' 'compare (1, -1073741824)' '[1, - 1073741824]' 'case 0 of -1073741824 -> 1 | _ -> 0 esac'; do
  >   printf 'write (%s)\n' "$e" > min.lama; streams x32 -c min.lama; streams legacy -c min.lama
  > done
  exit 255
  stderr: Error: integer constant 1073741824 is out of range at min.lama:1:9
  exit 255
  stderr: Error: integer constant 1073741824 is out of range at min.lama:1:9
  exit 255
  stderr: Error: integer constant 1073741824 is out of range at min.lama:1:9
  exit 255
  stderr: Error: integer constant 1073741824 is out of range at min.lama:1:9
  exit 255
  stderr: Error: integer constant 1073741824 is out of range at min.lama:1:21
  exit 255
  stderr: Error: integer constant 1073741824 is out of range at min.lama:1:21
  exit 255
  stderr: Error: integer constant 1073741824 is out of range at min.lama:1:14
  exit 255
  stderr: Error: integer constant 1073741824 is out of range at min.lama:1:14
  exit 255
  stderr: Error: integer constant 1073741824 is out of range at min.lama:1:19
  exit 255
  stderr: Error: integer constant 1073741824 is out of range at min.lama:1:19
  $ cat > min.lama <<'EOF'
  > write (-1073741823 - 1);
  > write (case -1073741823 - 1 of -1073741823 -> 0 | x -> x esac)
  > EOF
  $ x32 min.lama -o min && ./min
  -1073741824
  -1073741824
  $ legacy min.lama -o min && ./min
  -1073741824
  -1073741824

The range is that of the code the driver generates: the interpreters and the VM, whose integers are
63-bit, take the literal as on x86-64, whatever the target:

  $ for m in -i -s; do x32 $m big.lama; done
  1073741824
  1073741824

A missing source file, and a source file whose name does not end in ".lama":

  $ targets nonexist.lama
  [x32]
  exit 255
  stderr: Error: nonexist.lama: No such file or directory
  [legacy]
  exit 255
  stderr: Error: nonexist.lama: No such file or directory
  $ cat > ok.txt <<'EOF'
  > write (1)
  > EOF
  $ targets ok.txt
  [x32]
  exit 255
  stderr: Error: the name of the source file "ok.txt" is not of the form <name>.lama
  [legacy]
  exit 255
  stderr: Error: the name of the source file "ok.txt" is not of the form <name>.lama
  $ targets -c ok.txt
  [x32]
  exit 255
  stderr: Error: the name of the source file "ok.txt" is not of the form <name>.lama
  [legacy]
  exit 255
  stderr: Error: the name of the source file "ok.txt" is not of the form <name>.lama

A failure of the assembler or the linker, which reports the problem itself first (here, the runtime
library is not found: the runtime directory has the interface Std.i only):

  $ cp ok.txt ok.lama
  $ mkdir nolib && cp "$R/runtime/Std.i" nolib
  $ for t in "" -32 -m32-legacy; do
  >   "$R/src/Driver.exe" $t -runtime nolib ok.lama 2> err; echo "exit $?"; grep '^Error' err
  > done
  exit 255
  Error: the assembler or the linker (gcc) failed with exit code 1
  exit 255
  Error: the assembler or the linker (gcc) failed with exit code 1
  exit 255
  Error: the assembler or the linker (gcc) failed with exit code 1

-m32-legacy and -64 contradict each other:

  $ streams "$R/src/Driver.exe" -m32-legacy -64 ok.lama
  exit 255
  stderr: Error: Options '-m32-legacy' and '-64' are incompatible
