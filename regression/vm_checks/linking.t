The virtual machine links the units of a program when it loads them: a reference that does not
resolve is an error, and the program does not run.

  $ lamac () { ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -I . "$@"; }
  $ VM=../../virtual_machine/lama.exe

Main uses the public global y of A. Its interface is compiled with -c, as for native code.

  $ cat > A.lama <<EOF
  > public y = 7;
  > public fun g (a) { a + 1 }
  > EOF
  $ cat > Main.lama <<EOF
  > import A;
  > write (y);
  > write (g (1))
  > EOF
  $ lamac -c A.lama && lamac -b A.lama && lamac -b Main.lama
  $ $VM Main.bc
  7
  2

A is changed and recompiled without y, Main is not: the global y of A is undefined.

  $ sed 's/y = 7/z = 7/' A.lama > A2.lama && mv A2.lama A.lama
  $ lamac -b A.lama
  $ $VM Main.bc
  Error: Main.bc: at 0x0000000e: undefined global variable 'y'
  [1]

The same for a function.

  $ sed 's/fun g/fun h/' A.lama > A2.lama && mv A2.lama A.lama
  $ lamac -b A.lama
  $ sed 's/write (y);//' Main.lama > Main2.lama && lamac -b Main2.lama
  $ $VM Main2.bc
  Error: Main2.bc: at 0x00000013: undefined function 'g'
  [1]
