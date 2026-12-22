The same as files.t, for the VM and the x86-32 code with the shared runtime (-32) and with the
legacy one (-m32-legacy), built on Linux only; and, in these modes and in the x86-64 code, files of
Linux.

  $ R=$(cd ../.. && pwd)
  $ x64 () { "$R/src/Driver.exe" -runtime "$R/runtime" -I "$R/runtime" "$@"; }
  $ vm () { "$R/src/Driver.exe" -runtime "$R/runtime" -I "$R/runtime" -b "$@"; }
  $ x32 () { "$R/src/Driver.exe" -32 -runtime "$R/runtime/x32" -I "$R/runtime/x32" "$@"; }
  $ legacy () { "$R/src/Driver.exe" -m32-legacy -runtime "$R/runtime32" -I "$R/runtime32" "$@"; }
  $ build () { x64 $1.lama -o $1.x64 && vm $1.lama && x32 $1.lama -o $1.x32 && legacy $1.lama -o $1.legacy; }
  $ run () {
  >   ./$1.x64; echo "x64: $?"
  >   "$R/virtual_machine/lama.exe" $1.bc; echo "vm: $?"
  >   ./$1.x32; echo "x32: $?"
  >   ./$1.legacy; echo "legacy: $?"
  > }
  $ mkdir dir
  $ cat > dir.lama <<'EOF'
  > printf ("%s\n", fread ("dir"))
  > EOF
  $ build dir && run dir
  *** FAILURE: fread ("dir"): Is a directory
  x64: 255
  *** FAILURE: fread ("dir"): Is a directory
  vm: 255
  *** FAILURE: fread ("dir"): Is a directory
  x32: 255
  *** FAILURE: fread ("dir"): Is a directory
  legacy: 255
  $ cat > stdin.lama <<'EOF'
  > printf ("[%s]\n", fread ("/dev/stdin"))
  > EOF
  $ build stdin
  $ printf 'abc\n' | ./stdin.x64; printf 'abc\n' | "$R/virtual_machine/lama.exe" stdin.bc; printf 'abc\n' | ./stdin.x32; printf 'abc\n' | ./stdin.legacy
  [abc
  ]
  [abc
  ]
  [abc
  ]
  [abc
  ]

The size of a file of /proc is 0, whatever its contents: fread read nothing from it

  $ cat > proc.lama <<'EOF'
  > printf ("%s\n", substring (fread ("/proc/self/status"), 0, 5))
  > EOF
  $ build proc && run proc
  Name:
  x64: 0
  Name:
  vm: 0
  Name:
  x32: 0
  Name:
  legacy: 0

fwrite and fclose fail when the data cannot be written, also when the stream has buffered them and
only fclose writes them; the error was lost

  $ cat > full.lama <<'EOF'
  > fwrite ("/dev/full", "abc")
  > EOF
  $ build full && run full
  *** FAILURE: fwrite ("/dev/full"): No space left on device
  x64: 255
  *** FAILURE: fwrite ("/dev/full"): No space left on device
  vm: 255
  *** FAILURE: fwrite ("/dev/full"): No space left on device
  x32: 255
  *** FAILURE: fwrite ("/dev/full"): No space left on device
  legacy: 255
  $ cat > fclose.lama <<'EOF'
  > var f = fopen ("/dev/full", "w");
  > fprintf (f, "abc");
  > fclose (f);
  > printf ("closed\n")
  > EOF
  $ build fclose && run fclose
  *** FAILURE: fclose (...): No space left on device
  x64: 255
  *** FAILURE: fclose (...): No space left on device
  vm: 255
  *** FAILURE: fclose (...): No space left on device
  x32: 255
  *** FAILURE: fclose (...): No space left on device
  legacy: 255
