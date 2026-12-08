A definition of a program may have the name of a function, of the variable or of an infix operator
of Std: it shadows that of Std in its scope, as any definition shadows a name of an imported unit
(see ../test137.lama, ../test138.lama and ../../stdlib/regression/test66.lama). A public
definition may not have such a name: both units would export it, and the program could not be
linked (nor loaded by the VM). This is a compile-time error in every mode, reported at the name. The
error comes before linking, so the x86-32 targets need no runtime of their own here.

  $ compile () {
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -I . $1.lama -o $1; echo "x64: $?"
  >   ../../src/Driver.exe -32 -runtime ../../runtime -I ../../runtime -I . $1.lama -o $1; echo "x32: $?"
  >   ../../src/Driver.exe -m32-legacy -runtime ../../runtime -I ../../runtime -I . $1.lama -o $1; echo "x32-legacy: $?"
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -I . -b $1.lama; echo "-b: $?"
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -I . -s $1.lama < /dev/null; echo "-s: $?"
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -I . -i $1.lama < /dev/null; echo "-i: $?"
  > }

A function, the variable and an infix operator of Std:

  $ cat > pub_fun.lama <<'EOF'
  > public fun length (x) { 7 }
  > write (length (1))
  > EOF
  $ compile pub_fun
  Error: public name "length" is already defined in unit Std at pub_fun.lama:1:12
  x64: 255
  Error: public name "length" is already defined in unit Std at pub_fun.lama:1:12
  x32: 255
  Error: public name "length" is already defined in unit Std at pub_fun.lama:1:12
  x32-legacy: 255
  Error: public name "length" is already defined in unit Std at pub_fun.lama:1:12
  -b: 255
  Error: public name "length" is already defined in unit Std at pub_fun.lama:1:12
  -s: 255
  Error: public name "length" is already defined in unit Std at pub_fun.lama:1:12
  -i: 255
  $ cat > pub_var.lama <<'EOF'
  > var x = 1;
  > public y = 2, sysargs = 3;
  > write (sysargs)
  > EOF
  $ compile pub_var
  Error: public name "sysargs" is already defined in unit Std at pub_var.lama:2:15
  x64: 255
  Error: public name "sysargs" is already defined in unit Std at pub_var.lama:2:15
  x32: 255
  Error: public name "sysargs" is already defined in unit Std at pub_var.lama:2:15
  x32-legacy: 255
  Error: public name "sysargs" is already defined in unit Std at pub_var.lama:2:15
  -b: 255
  Error: public name "sysargs" is already defined in unit Std at pub_var.lama:2:15
  -s: 255
  Error: public name "sysargs" is already defined in unit Std at pub_var.lama:2:15
  -i: 255
  $ cat > pub_infix.lama <<'EOF'
  > public infixl ++ before + (x, y) { x * 10 + y }
  > write (1 ++ 2 + 3)
  > EOF
  $ compile pub_infix
  Error: public name "infix ++" is already defined in unit Std at pub_infix.lama:1:15
  x64: 255
  Error: public name "infix ++" is already defined in unit Std at pub_infix.lama:1:15
  x32: 255
  Error: public name "infix ++" is already defined in unit Std at pub_infix.lama:1:15
  x32-legacy: 255
  Error: public name "infix ++" is already defined in unit Std at pub_infix.lama:1:15
  -b: 255
  Error: public name "infix ++" is already defined in unit Std at pub_infix.lama:1:15
  -s: 255
  Error: public name "infix ++" is already defined in unit Std at pub_infix.lama:1:15
  -i: 255

The same for a public name of another unit that the program imports:

  $ cat > ArgsLib.lama <<'EOF'
  > public fun nargs () { length (sysargs) }
  > public fun len (x) { length (x) }
  > EOF
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -c ArgsLib.lama
  $ cat > pub_import.lama <<'EOF'
  > import ArgsLib;
  > public fun len (x) { 0 }
  > write (len (1))
  > EOF
  $ compile pub_import
  Error: public name "len" is already defined in unit ArgsLib at pub_import.lama:2:12
  x64: 255
  Error: public name "len" is already defined in unit ArgsLib at pub_import.lama:2:12
  x32: 255
  Error: public name "len" is already defined in unit ArgsLib at pub_import.lama:2:12
  x32-legacy: 255
  Error: public name "len" is already defined in unit ArgsLib at pub_import.lama:2:12
  -b: 255
  Error: public name "len" is already defined in unit ArgsLib at pub_import.lama:2:12
  -s: 255
  Error: public name "len" is already defined in unit ArgsLib at pub_import.lama:2:12
  -i: 255

A public external variable is not a definition: it exports the variable of Std again.

  $ cat > pub_external.lama <<'EOF'
  > public external sysargs;
  > write (length (sysargs))
  > EOF
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime pub_external.lama -o pub_external
  $ ./pub_external a b
  3

The shadowing is in the program only: the units that it imports still use the definitions of Std.
ArgsLib reads sysargs and calls length, the program defines both (here x86-64; see
std_names_linux.t for the VM and the x86-32 code):

  $ cat > shadow_import.lama <<'EOF'
  > import ArgsLib;
  > var sysargs = 5;
  > fun length (x) { 42 }
  > write (sysargs);
  > write (nargs ());
  > write (len ("abc"));
  > write (length ("abc"))
  > EOF
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -I . shadow_import.lama -o shadow_import
  $ ./shadow_import a b
  5
  3
  3
  42
