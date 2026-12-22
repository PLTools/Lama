The same as paths.t, for the x86-32 targets (Linux only): the names of files are passed to the
assembler and the linker as they are, and written correctly into the assembly code.

  $ mkdir "rt dir" "rt legacy" "src dir"
  $ cp ../../runtime/x32/runtime.a ../../runtime/x32/Std.i "rt dir"
  $ cp ../../runtime32/runtime.a ../../runtime32/Std.i "rt legacy"
  $ cat > "src dir/x;touch INJECTED;\"\\.lama" <<'END'
  > write (42)
  > END
  $ cd "src dir" && ../../../src/Driver.exe -32 -runtime "../rt dir" -I "../rt dir" "x;touch INJECTED;\"\\.lama" -o "x32 out" && cd ..
  $ "src dir/x32 out"
  42
  $ cd "src dir" && ../../../src/Driver.exe -m32-legacy -runtime "../rt legacy" -I "../rt legacy" "x;touch INJECTED;\"\\.lama" -o "legacy out" && cd ..
  $ "src dir/legacy out"
  42
  $ test -e INJECTED || test -e "src dir/INJECTED" || echo "no INJECTED"
  no INJECTED
