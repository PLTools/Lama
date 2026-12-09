The variadic functions of the standard library need the arguments before the variadic ones: a call
with fewer is a compile-time error for every target (the program would crash otherwise). The error
comes before linking, so the x86-32 targets need no runtime of their own here.

  $ echo 'printf ()' > printf.lama
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime printf.lama -o printf
  Error: function "printf" expects at least 1 argument, 0 given at printf.lama:1:1
  [255]
  $ ../../src/Driver.exe -32 -runtime ../../runtime -I ../../runtime printf.lama -o printf
  Error: function "printf" expects at least 1 argument, 0 given at printf.lama:1:1
  [255]
  $ ../../src/Driver.exe -m32-legacy -runtime ../../runtime -I ../../runtime printf.lama -o printf
  Error: function "printf" expects at least 1 argument, 0 given at printf.lama:1:1
  [255]
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -b printf.lama
  Error: function "printf" expects at least 1 argument, 0 given at printf.lama:1:1
  [255]

  $ echo 'sprintf ()' > sprintf.lama
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime sprintf.lama -o sprintf
  Error: function "sprintf" expects at least 1 argument, 0 given at sprintf.lama:1:1
  [255]
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -b sprintf.lama
  Error: function "sprintf" expects at least 1 argument, 0 given at sprintf.lama:1:1
  [255]

  $ echo 'fun f (file) { fprintf (file) }' > fprintf.lama
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime fprintf.lama -o fprintf
  Error: function "fprintf" expects at least 2 arguments, 1 given at fprintf.lama:1:16
  [255]
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -b fprintf.lama
  Error: function "fprintf" expects at least 2 arguments, 1 given at fprintf.lama:1:16
  [255]

  $ echo 'failure ()' > failure.lama
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime failure.lama -o failure
  Error: function "failure" expects at least 1 argument, 0 given at failure.lama:1:1
  [255]
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -b failure.lama
  Error: function "failure" expects at least 1 argument, 0 given at failure.lama:1:1
  [255]

  $ echo 'assert (true)' > assert.lama
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime assert.lama -o assert
  Error: function "assert" expects at least 2 arguments, 1 given at assert.lama:1:1
  [255]
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -b assert.lama
  Error: function "assert" expects at least 2 arguments, 1 given at assert.lama:1:1
  [255]

The arguments before the variadic ones are enough:

  $ cat > enough.lama <<'EOF'
  > var f = fopen ("out", "w"); fprintf (f, "%s\n", sprintf ("ok")); fclose (f); printf ("%s", fread ("out"))
  > EOF
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime enough.lama -o enough
  $ ./enough
  ok

A variadic function called by its name in tail position is called by a jump, as any function is: its
wrapper in printf.S takes the number of all the arguments in %r11, which a tail call sets as a call
does:

  $ cat > tail.lama <<'EOF'
  > fun say (fmt, x) { printf (fmt, x) }
  > fun fail (fmt, x) { failure (fmt, x) }
  > say ("%d\n", 5);
  > say ("%s\n", "five");
  > fail ("failed with %d\n", 6)
  > EOF
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime tail.lama -o tail && ./tail
  5
  five
  *** FAILURE: failed with 6
  [255]
  $ grep -E -c '(call|jmp)[[:space:]]+_?L(printf|failure)$' tail.s
  2
  $ grep -E -c 'jmp[[:space:]]+_?L(printf|failure)$' tail.s
  2
