The same as tags.t, for the VM and the x86-32 code (-32 with the shared runtime, -m32-legacy with
the legacy one), built on Linux only: the same constructor is the same tag in every unit,
constructors whose names share their first 10 characters (5 on x86-32) are different tags, and the
lists of the runtime are those of the program. The VM takes the tags of all the units from the
runtime, by their names.

  $ R=$(cd ../.. && pwd)
  $ vm () { "$R/src/Driver.exe" -runtime "$R/runtime" -I "$R/runtime" -I . -b "$@"; }
  $ x32 () { "$R/src/Driver.exe" -32 -runtime "$R/runtime/x32" -I "$R/runtime/x32" -I . "$@"; }
  $ legacy () { "$R/src/Driver.exe" -m32-legacy -runtime "$R/runtime32" -I "$R/runtime32" -I . "$@"; }
  $ mkdir vm x32 legacy && for t in vm x32 legacy; do cp *.lama $t; done
  $ cd vm && vm TagsA.lama && vm TagsB.lama && vm tags_units.lama && vm tags_runtime_lists.lama && cd ..
  $ for t in x32 legacy; do
  >   (cd $t && $t -c TagsA.lama && $t -c TagsB.lama && $t tags_units.lama -o tags_units && $t tags_runtime_lists.lama -o tags_runtime_lists)
  > done
  $ run () {
  >   (cd vm && "$R/virtual_machine/lama.exe" $1.bc); echo "vm: $?"
  >   (cd x32 && ./$1); echo "x32: $?"
  >   (cd legacy && ./$1); echo "x32-legacy: $?"
  > }
  $ run tags_units
  same: {1, 1, 1, 0, 2, 2, 3, 1, 5}
  different: {0, 0, 0, -1, 1, 0}
  lists: {1, 1, 1, 1, 1, 1, 1}
  vm: 0
  same: {1, 1, 1, 0, 2, 2, 3, 1, 5}
  different: {0, 0, 0, -1, 1, 0}
  lists: {1, 1, 1, 1, 1, 1, 1}
  x32: 0
  same: {1, 1, 1, 0, 2, 2, 3, 1, 5}
  different: {0, 0, 0, -1, 1, 0}
  lists: {1, 1, 1, 1, 1, 1, 1}
  x32-legacy: 0
  $ run tags_runtime_lists
  {1, 2} {Abcdefghijklmnop}
  vm: 0
  {1, 2} {Abcdefghijklmnop}
  x32: 0
  {1, 2} {Abcdefghijklmnop}
  x32-legacy: 0

Each unit defines the tags that it uses, as weak symbols (W), and the program has one of each (on
x86-64 too). The program that has no lists gets the tag of the lists from the runtime, where it is a
weak symbol of C (V):

  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -I . -c TagsB.lama
  $ nm TagsB.o | awk '/\.tag$/ { print $3, $2 }' | LC_ALL=C sort
  Abcdefghijk1.tag W
  Abcdefghijk2.tag W
  Abcdefghijk3.tag W
  cons.tag W
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -I . -c TagsA.lama
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -I . tags_units.lama -o tags_units
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -I . tags_runtime_lists.lama -o tags_runtime_lists
  $ for p in tags_units tags_runtime_lists x32/tags_units x32/tags_runtime_lists legacy/tags_units legacy/tags_runtime_lists; do
  >   echo "$p:"; nm $p | awk '/\.tag$/ { print " ", $3, $2 }' | LC_ALL=C sort
  > done
  tags_units:
    Abcdefghijk1.tag W
    Abcdefghijk2.tag W
    Abcdefghijk3.tag W
    cons.tag W
  tags_runtime_lists:
    Abcdefghijklmnop.tag W
    cons.tag V
  x32/tags_units:
    Abcdefghijk1.tag W
    Abcdefghijk2.tag W
    Abcdefghijk3.tag W
    cons.tag W
  x32/tags_runtime_lists:
    Abcdefghijklmnop.tag W
    cons.tag V
  legacy/tags_units:
    Abcdefghijk1.tag W
    Abcdefghijk2.tag W
    Abcdefghijk3.tag W
    cons.tag W
  legacy/tags_runtime_lists:
    Abcdefghijklmnop.tag W
    cons.tag V
