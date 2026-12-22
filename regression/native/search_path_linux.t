The same as search_path.t for the x86-32 targets (-32 with the shared runtime, -m32-legacy with the
legacy one) and the VM, built on Linux only: a unit given with -I is taken before one of the same
name in the runtime directory, which also holds the standard library, and Std is taken from the
runtime directory only.

  $ R=$(cd ../.. && pwd)
  $ mkdir -p inst/x32 inst/x32-legacy
  $ cp "$R/runtime/x32/runtime.a" "$R/runtime/x32/Std.i" "$R/stdlib/x32/List.i" "$R/stdlib/x32/List.o" inst/x32
  $ cp "$R/runtime32/runtime.a" "$R/runtime32/Std.i" "$R/stdlib/x32-legacy/List.i" "$R/stdlib/x32-legacy/List.o" inst/x32-legacy
  $ export LAMA=$PWD/inst
  $ cat > List.lama <<'EOF'
  > public fun mine () { 42 }
  > EOF
  $ cat > main.lama <<'EOF'
  > import List;
  > write (mine ())
  > EOF
  $ for t in -32 -m32-legacy; do
  >   rm -rf mine && mkdir mine && cp List.lama mine && (cd mine && "$R/src/Driver.exe" $t -c List.lama) &&
  >   "$R/src/Driver.exe" $t -I mine main.lama && ./main; echo "$t: $?"
  >   "$R/src/Driver.exe" $t main.lama; echo "$t: $?"
  > done
  42
  -32: 0
  Error: undefined name "mine" at main.lama:2:8
  -32: 255
  42
  -m32-legacy: 0
  Error: undefined name "mine" at main.lama:2:8
  -m32-legacy: 255

Std comes from the runtime directory only:

  $ mkdir -p norun/x32 norun/x32-legacy
  $ for t in -32 -m32-legacy; do LAMA=$PWD/norun "$R/src/Driver.exe" $t -I "$R/runtime32" -c List.lama; echo "$t: $?"; done
  Error: could not find an interface file for import "Std" in the runtime directory "$TESTCASE_ROOT/norun/x32"
  -32: 255
  Error: could not find an interface file for import "Std" in the runtime directory "$TESTCASE_ROOT/norun/x32-legacy"
  -m32-legacy: 255

The VM has no runtime directory: Std is a part of it, and it searches the units in the directory of
the bytecode file, then in the directories given with -I, in the order of the options. A unit of the
program is thus taken before one of the standard library given after it, as in the compiler:

  $ mkdir -p bc && cp List.lama main.lama bc && cd bc
  $ "$R/src/Driver.exe" -runtime "$R/runtime" -b List.lama
  $ "$R/src/Driver.exe" -runtime "$R/runtime" -I . -b main.lama
  $ "$R/virtual_machine/lama.exe" -I "$R/stdlib/x64" main.bc
  42
  $ "$R/virtual_machine/lama.exe" -I . -I "$R/stdlib/x64" main
  42
  $ "$R/virtual_machine/lama.exe" -I "$R/stdlib/x64" -I . main
  Error: main.bc: at 0x0000000e: undefined function 'mine'
  [1]
