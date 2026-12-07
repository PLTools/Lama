Locals read before they are assigned are 0, also in a frame padded to an even number of words:

  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime stale_local.lama -o stale_local
  $ ./stale_local
  0
  0

The padding word of a frame is not taken for a GC root: the heap is compacted in place, so a stale
pointer left there may point into the middle of a live object.

  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime stale_root.lama -o stale_root
  $ ./stale_root
  0
