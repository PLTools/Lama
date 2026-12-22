The warnings about a program are reported in the order of the source, by line and column, each once,
in every mode, although the compiler finds them in another order: the top-level expression before
the functions, the functions in the reverse order of their definitions, and the right side of an
assignment to a conditional twice. Here "lazy" calls the function makeLazy of the program (see
implicit_calls.t):

  $ cat > order.lama <<'EOF'
  > fun makeLazy (f) { f }
  > fun h () { lazy 4 } fun f () { lazy 1 }
  > var g = fun () { lazy 2 }, x, y;
  > fun k (c) { if c then x else y fi := lazy 5 }
  > lazy 3;
  > k (1);
  > write (h () () + f () () + g () () + x () + 3)
  > EOF
  $ lamac () { ../../src/Driver.exe -runtime ../../runtime -I ../../stdlib/x64 "$@"; }
  $ for m in -i -s -b -c; do lamac $m order.lama; echo "$m: $?"; done
  Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at order.lama:2:12
  Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at order.lama:2:32
  Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at order.lama:3:18
  Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at order.lama:4:38
  Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at order.lama:5:1
  15
  -i: 0
  Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at order.lama:2:12
  Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at order.lama:2:32
  Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at order.lama:3:18
  Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at order.lama:4:38
  Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at order.lama:5:1
  15
  -s: 0
  Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at order.lama:2:12
  Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at order.lama:2:32
  Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at order.lama:3:18
  Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at order.lama:4:38
  Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at order.lama:5:1
  -b: 0
  Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at order.lama:2:12
  Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at order.lama:2:32
  Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at order.lama:3:18
  Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at order.lama:4:38
  Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at order.lama:5:1
  -c: 0
  $ lamac order.lama && ./order
  Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at order.lama:2:12
  Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at order.lama:2:32
  Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at order.lama:3:18
  Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at order.lama:4:38
  Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at order.lama:5:1
  15

The warnings found before an error come first:

  $ cat > error.lama <<'EOF'
  > fun makeLazy (f) { f }
  > fun f () { y }
  > fun h () { lazy 4 }
  > lazy 3;
  > write (1)
  > EOF
  $ for m in -i -s -b -c; do lamac $m error.lama; echo "$m: $?"; done
  Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at error.lama:3:12
  Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at error.lama:4:1
  Error: undefined name "y" at error.lama:2:12
  -i: 255
  Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at error.lama:3:12
  Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at error.lama:4:1
  Error: undefined name "y" at error.lama:2:12
  -s: 255
  Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at error.lama:3:12
  Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at error.lama:4:1
  Error: undefined name "y" at error.lama:2:12
  -b: 255
  Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at error.lama:3:12
  Warning: "lazy" calls the function "makeLazy" of the program, not that of unit Lazy at error.lama:4:1
  Error: undefined name "y" at error.lama:2:12
  -c: 255
