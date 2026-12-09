fread reads a file up to its end, whatever size fseek and ftell give for it. A directory, which
fopen opens, cannot be read: that is a failure with the message of the C library (fread took the
"size" of the directory, LONG_MAX on ext4, for that of its contents, and failed to allocate a
string of that length). A pipe has no size: fread failed with "Illegal seek".

  $ R=$(cd ../.. && pwd)
  $ x64 () { "$R/src/Driver.exe" -runtime "$R/runtime" -I "$R/runtime" "$@"; }
  $ mkdir dir
  $ cat > dir.lama <<'EOF'
  > printf ("%s\n", fread ("dir"))
  > EOF
  $ x64 dir.lama -o dir.exe && ./dir.exe
  *** FAILURE: fread ("dir"): Is a directory
  [255]
  $ cat > stdin.lama <<'EOF'
  > printf ("[%s]\n", fread ("/dev/stdin"))
  > EOF
  $ x64 stdin.lama -o stdin && printf 'abc\ndef\n' | ./stdin
  [abc
  def
  ]

A file that cannot be opened or read is a failure as before; the contents written with fwrite and
fprintf are read back:

  $ cat > rw.lama <<'EOF'
  > var f;
  > fwrite ("a", "");
  > printf ("[%s]\n", fread ("a"));
  > fwrite ("a", "xyz");
  > printf ("[%s]\n", fread ("a"));
  > f := fopen ("b", "w");
  > fprintf (f, "%d %s\n", 1, "b");
  > fclose (f);
  > printf ("[%s]\n", fread ("b"));
  > printf ("%d %d %d\n", fexists ("a"), fexists ("dir"), fexists ("c"));
  > fread ("c")
  > EOF
  $ x64 rw.lama -o rw && ./rw
  []
  [xyz]
  [1 b
  ]
  1 1 0
  *** FAILURE: fread ("c"): No such file or directory
  [255]
  $ cat > wdir.lama <<'EOF'
  > fwrite ("dir", "x")
  > EOF
  $ x64 wdir.lama -o wdir && ./wdir
  *** FAILURE: fwrite ("dir"): Is a directory
  [255]
