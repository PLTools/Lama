The virtual machine links the units of a program when it loads them: a reference that does not
resolve is an error, and the program does not run.

  $ lamac () { ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -I . "$@"; }
  $ VM=../../virtual_machine/lama.exe

Main uses the public global y of A. Its interface (A.i) is written by -b, as by -c for native code.

  $ cat > A.lama <<EOF
  > public y = 7;
  > public fun g (a) { a + 1 }
  > EOF
  $ cat > Main.lama <<EOF
  > import A;
  > write (y);
  > write (g (1))
  > EOF
  $ lamac -b A.lama && lamac -b Main.lama
  $ $VM Main.bc
  7
  2

A is changed and recompiled without y, Main is not: the global y of A is undefined.

  $ sed 's/write (y);//' Main.lama > Main2.lama && lamac -b Main2.lama
  $ sed 's/y = 7/z = 7/' A.lama > A2.lama && mv A2.lama A.lama
  $ lamac -b A.lama
  $ $VM Main.bc
  Error: Main.bc: at 0x0000000e: undefined global variable 'y'
  [1]

The same for a function (Main2, which does not use y, was compiled before A changed).

  $ sed 's/fun g/fun h/' A.lama > A2.lama && mv A2.lama A.lama
  $ lamac -b A.lama
  $ $VM Main2.bc
  Error: Main2.bc: at 0x00000013: undefined function 'g'
  [1]

A public function or global variable of a unit must not have the name of one of the runtime: it
would hide it for the units loaded after it. The compiler does not let a unit define one (see
../native/std_names.t), the VM rejects a bytecode file that has one (see malformed.t), as the native
linker reports the clash ("multiple definition of `Llength'").

  $ cat > U.lama <<EOF
  > public fun length (x) { 0 }
  > EOF
  $ lamac -b U.lama
  Error: public name "length" is already defined in unit Std at U.lama:1:12
  [255]

Nor the name of a public symbol of another unit.

  $ cat > B.lama <<EOF
  > public fun h (a) { a + 2 }
  > EOF
  $ cat > Main5.lama <<EOF
  > import A;
  > import B;
  > write (h (1))
  > EOF
  $ lamac -c A.lama && lamac -c B.lama && lamac -b B.lama && lamac -b Main5.lama
  $ $VM Main5.bc
  Error: B.bc: multiple definition of function 'h', first defined in A.bc
  [1]

The units of a program must not import each other in a cycle: the error names the unit whose import
closes it.

  $ cat > C2.lama <<EOF
  > public fun c2 () { 2 }
  > EOF
  $ lamac -b C2.lama
  $ cat > C1.lama <<EOF
  > import C2;
  > public fun c1 () { 1 }
  > write (c2 ())
  > EOF
  $ lamac -b C1.lama
  $ cat > C2.lama <<EOF
  > import C1;
  > public fun c2 () { c1 () + 1 }
  > EOF
  $ lamac -b C2.lama
  $ $VM C1.bc
  Error: C2.bc: circular import of unit 'C1'
  [1]

A bytecode file given to the VM is that file: if there is no such file, the VM does not run a unit
of its name that it finds in the search path (the standard library is in it too, see
../native/install_linux.t), it names the file:

  $ mkdir lib && cat > lib/Hello.lama <<EOF
  > write (42)
  > EOF
  $ (cd lib && ../../../src/Driver.exe -runtime ../../../runtime -b Hello.lama)
  $ $VM -I lib lib/Hello.bc
  42
  $ $VM -I lib Hello.bc
  Error: Hello.bc: No such file or directory
  [1]
  $ $VM -I lib elsewhere/Hello.bc
  Error: elsewhere/Hello.bc: No such file or directory
  [1]
  $ $VM -I lib Hello
  42
