The same as the end of std_names.t, for the VM and the x86-32 code (-32 with the shared runtime,
-m32-legacy with the legacy one), built on Linux only: a program defines sysargs and length, the
unit ArgsLib that it imports still uses those of Std.

  $ R=$(cd ../.. && pwd)
  $ x32 () { "$R/src/Driver.exe" -32 -runtime "$R/runtime/x32" -I "$R/runtime/x32" -I . "$@"; }
  $ legacy () { "$R/src/Driver.exe" -m32-legacy -runtime "$R/runtime32" -I "$R/runtime32" -I . "$@"; }
  $ bc () { "$R/src/Driver.exe" -runtime "$R/runtime" -I "$R/runtime" -I . -b "$@"; }
  $ cat > ArgsLib.lama <<'EOF'
  > public fun nargs () { length (sysargs) }
  > public fun len (x) { length (x) }
  > EOF
  $ cat > shadow_import.lama <<'EOF'
  > import ArgsLib;
  > var sysargs = 5;
  > fun length (x) { 42 }
  > write (sysargs);
  > write (nargs ());
  > write (len ("abc"));
  > write (length ("abc"))
  > EOF
  $ bc ArgsLib.lama && bc shadow_import.lama && "$R/virtual_machine/lama.exe" shadow_import.bc a b
  5
  3
  3
  42
  $ for t in x32 legacy; do
  >   mkdir $t && cp *.lama $t && (cd $t && $t -c ArgsLib.lama && $t shadow_import.lama && ./shadow_import a b); echo "$t: $?"
  > done
  5
  3
  3
  42
  x32: 0
  5
  3
  3
  42
  legacy: 0
