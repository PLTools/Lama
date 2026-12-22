The tag of an S-expression is the address of a symbol that holds the name of its constructor, which
every unit that makes or matches such an S-expression defines, and of which the linker keeps one: the
same constructor is the same tag in every unit, and constructors whose names share their first 10
characters are different tags, for "=", compare and case. The runtime makes lists with the tag of the
lists of the program, whether the program has lists of its own or not. The interpreters run one unit
only; see tags_linux.t for the VM and x86-32.

  $ c () { ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -I . "$@"; }
  $ c -c TagsA.lama && c -c TagsB.lama
  $ c tags_units.lama -o tags_units && ./tags_units
  same: {1, 1, 1, 0, 2, 2, 3, 1, 5}
  different: {0, 0, 0, -1, 1, 0}
  lists: {1, 1, 1, 1, 1, 1, 1}

A program with no list of its own, which has no tag of the lists, gets lists from the runtime:

  $ c tags_runtime_lists.lama -o tags_runtime_lists && ./tags_runtime_lists
  {1, 2} {Abcdefghijklmnop}
