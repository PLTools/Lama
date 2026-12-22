The driver searches a unit in the directories given with -I, in the order of the options, then in
the runtime directory, which also holds the standard library; Std, the interface of the runtime, is
taken from the runtime directory only. The VM and the x86-32 targets are in search_path_linux.t.

An installation as $LAMA/x64 has the runtime and the unit List of the standard library:

  $ mkdir -p inst/x64 && cp ../../runtime/runtime.a ../../runtime/Std.i ../../stdlib/x64/List.i ../../stdlib/x64/List.o inst/x64
  $ export LAMA=$PWD/inst
  $ cat > useslist.lama <<'EOF'
  > import List;
  > write (size ({1, 2, 3}))
  > EOF
  $ ../../src/Driver.exe useslist.lama && ./useslist
  3

A unit of the program can have the name of a unit of the standard library: given with -I, it is
taken instead, its interface and its object file alike:

  $ mkdir mine && cat > mine/List.lama <<'EOF'
  > public fun mine () { 42 }
  > EOF
  $ (cd mine && ../../../src/Driver.exe -c List.lama)
  $ cat > main.lama <<'EOF'
  > import List;
  > write (mine ())
  > EOF
  $ ../../src/Driver.exe -I mine main.lama && ./main
  42
  $ ../../src/Driver.exe -I mine -b main.lama

Without -I, the unit of the standard library is taken:

  $ ../../src/Driver.exe main.lama
  Error: undefined name "mine" at main.lama:2:8
  [255]

The interface of Std is that of the runtime the program is linked with: an interface Std.i in a
directory given with -I is not read, and a runtime directory without one is an error, in every mode:

  $ mkdir other && echo 'F,write,1;' > other/Std.i
  $ cat > hello.lama <<'EOF'
  > printf ("hello\n")
  > EOF
  $ ../../src/Driver.exe -I other hello.lama && ./hello
  hello
  $ mkdir -p norun/x64 && cp ../../runtime/runtime.a norun/x64
  $ for m in "" -c -b -s -i; do LAMA=$PWD/norun ../../src/Driver.exe $m -I ../../runtime hello.lama; echo "$m: $?"; done
  Error: could not find an interface file for import "Std" in the runtime directory "$TESTCASE_ROOT/norun/x64"
  : 255
  Error: could not find an interface file for import "Std" in the runtime directory "$TESTCASE_ROOT/norun/x64"
  -c: 255
  Error: could not find an interface file for import "Std" in the runtime directory "$TESTCASE_ROOT/norun/x64"
  -b: 255
  Error: could not find an interface file for import "Std" in the runtime directory "$TESTCASE_ROOT/norun/x64"
  -s: 255
  Error: could not find an interface file for import "Std" in the runtime directory "$TESTCASE_ROOT/norun/x64"
  -i: 255
  $ ../../src/Driver.exe -runtime norun/x64 -I ../../runtime -c hello.lama
  Error: could not find an interface file for import "Std" in the runtime directory "norun/x64"
  [255]
