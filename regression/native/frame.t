Locals read before they are assigned are 0, also in a frame padded to an even number of words.
The macOS linker warns that -ld_classic, which the compiler passes to it, is deprecated; the
warning is filtered out.

  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime stale_local.lama -o stale_local 2>&1 | sed '/-ld_classic is deprecated/d'
  $ ./stale_local
  0
  0

The padding word of a frame is not taken for a GC root: the heap is compacted in place, so a stale
pointer left there may point into the middle of a live object.

  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime stale_root.lama -o stale_root 2>&1 | sed '/-ld_classic is deprecated/d'
  $ ./stale_root
  0
