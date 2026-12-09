The compiler passes the names of files to the assembler and the linker as they are, whatever
characters they contain, and writes them correctly into the assembly code (.file, and the debug
information with -g).

A runtime and a library module in directories with spaces in their names:

  $ mkdir "rt dir" "lib dir" "src dir"
  $ cp ../../runtime/runtime.a ../../runtime/Std.i "rt dir"
  $ cat > "lib dir/M.lama" <<'END'
  > public fun hello (x) { write (x) }
  > END
  $ cd "lib dir" && ../../../src/Driver.exe -runtime "../rt dir" -I "../rt dir" -c M.lama && cd ..

A program whose name contains characters special to the shell; it must not run any command:

  $ cat > "src dir/x;touch INJECTED;.lama" <<'END'
  > import M;
  > hello (42)
  > END
  $ cd "src dir" && ../../../src/Driver.exe -runtime "../rt dir" -I "../rt dir" -I "../lib dir" "x;touch INJECTED;.lama" && cd ..
  $ "src dir/x;touch INJECTED;"
  42
  $ test -e INJECTED || test -e "src dir/INJECTED" || echo "no INJECTED"
  no INJECTED

Quotes, a backslash and a dollar sign in the name of the program and of the executable:

  $ cat > "src dir/it's \"a\" \\ \$HOME.lama" <<'END'
  > write (43)
  > END
  $ cd "src dir" && ../../../src/Driver.exe -runtime "../rt dir" -I "../rt dir" "it's \"a\" \\ \$HOME.lama" -o "out \$HOME" && cd ..
  $ "src dir/out \$HOME"
  43
  $ cd "src dir" && ../../../src/Driver.exe -runtime "../rt dir" -I "../rt dir" -g "it's \"a\" \\ \$HOME.lama" -o "out \$HOME" && cd ..
  $ "src dir/out \$HOME"
  43
