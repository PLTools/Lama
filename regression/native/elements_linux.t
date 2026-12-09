The index of an element selection is an integer, also on the left of ":=": another value is a
run-time failure in every mode. The elements of a closure can be selected in the native code and the
VM, but not in the interpreters, and an assignment to one is a run-time failure in every mode,
whatever the index. Linux only, for the VM and the x86-32 code.

  $ R=$(cd ../.. && pwd)
  $ lamac () { "$R/src/Driver.exe" -runtime "$R/runtime" -I "$R/runtime" "$@"; }
  $ six () {
  >   lamac -i $1.lama < /dev/null; echo "-i: $?"
  >   lamac -s $1.lama < /dev/null; echo "-s: $?"
  >   lamac -b $1.lama && "$R/virtual_machine/lama.exe" $1.bc; echo "vm: $?"
  >   lamac $1.lama -o $1.x64 && ./$1.x64; echo "x64: $?"
  >   "$R/src/Driver.exe" -32 -runtime "$R/runtime/x32" $1.lama -o $1.x32 && ./$1.x32; echo "x32: $?"
  >   "$R/src/Driver.exe" -m32-legacy -runtime "$R/runtime32" $1.lama -o $1.legacy && ./$1.legacy; echo "legacy: $?"
  > }

A string as the index, read and assigned (the compiled code used to write 5 into the first word of
the array, element 0 here):

  $ cat > read_index.lama <<'EOF'
  > var a = [1, 2];
  > write (a[0]);
  > write (a["x"])
  > EOF
  $ six read_index
  1
  *** FAILURE: unboxed value expected in .elem:2
  -i: 255
  1
  *** FAILURE: unboxed value expected in .elem:2
  -s: 255
  1
  *** FAILURE: unboxed value expected in .elem:2
  vm: 255
  1
  *** FAILURE: unboxed value expected in .elem:2
  x64: 255
  1
  *** FAILURE: unboxed value expected in .elem:2
  x32: 255
  1
  *** FAILURE: unboxed value expected in .elem:2
  legacy: 255
  $ cat > write_index.lama <<'EOF'
  > var a = [1, 2];
  > write (a[0]);
  > a["x"] := 5;
  > write (a[0])
  > EOF
  $ six write_index
  1
  *** FAILURE: unboxed value expected in .sta:2
  -i: 255
  1
  *** FAILURE: unboxed value expected in .sta:2
  -s: 255
  1
  *** FAILURE: unboxed value expected in .sta:2
  vm: 255
  1
  *** FAILURE: unboxed value expected in .sta:2
  x64: 255
  1
  *** FAILURE: unboxed value expected in .sta:2
  x32: 255
  1
  *** FAILURE: unboxed value expected in .sta:2
  legacy: 255

An array and an S-expression as the index of an element of a string and of an S-expression:

  $ cat > write_index2.lama <<'EOF'
  > var t = A (1, 2);
  > t[1] := 3;
  > write (t[1]);
  > t[A] := 4;
  > write (t[1])
  > EOF
  $ six write_index2
  3
  *** FAILURE: unboxed value expected in .sta:2
  -i: 255
  3
  *** FAILURE: unboxed value expected in .sta:2
  -s: 255
  3
  *** FAILURE: unboxed value expected in .sta:2
  vm: 255
  3
  *** FAILURE: unboxed value expected in .sta:2
  x64: 255
  3
  *** FAILURE: unboxed value expected in .sta:2
  x32: 255
  3
  *** FAILURE: unboxed value expected in .sta:2
  legacy: 255
  $ cat > write_index3.lama <<'EOF'
  > var s = "ab";
  > s[1] := 65;
  > write (s[1]);
  > s[[0]] := 66;
  > write (s[0])
  > EOF
  $ six write_index3
  65
  *** FAILURE: unboxed value expected in .sta:2
  -i: 255
  65
  *** FAILURE: unboxed value expected in .sta:2
  -s: 255
  65
  *** FAILURE: unboxed value expected in .sta:2
  vm: 255
  65
  *** FAILURE: unboxed value expected in .sta:2
  x64: 255
  65
  *** FAILURE: unboxed value expected in .sta:2
  x32: 255
  65
  *** FAILURE: unboxed value expected in .sta:2
  legacy: 255

The elements of a closure can be selected in the native code and the VM, within its bounds, but not
in the interpreters: the element 0 is its code, which is undefined as a value (so the program drops
it), and the elements after it are the values that it captures:

  $ cat > closure_read.lama <<'EOF'
  > fun make (n) { fun () { n } }
  > var f = make (5);
  > write (f ());
  > write (f[1])
  > EOF
  $ six closure_read
  5
  *** FAILURE: the elements of a closure are not available in the interpreters
  -i: 255
  5
  *** FAILURE: the elements of a closure are not available in the interpreters
  -s: 255
  5
  5
  vm: 0
  5
  5
  x64: 0
  5
  5
  x32: 0
  5
  5
  legacy: 0

  $ cat > closure_code.lama <<'EOF'
  > fun make (n) { fun () { n } }
  > var f = make (5);
  > write (f ());
  > f[0];
  > write (f ())
  > EOF
  $ six closure_code
  5
  *** FAILURE: the elements of a closure are not available in the interpreters
  -i: 255
  5
  *** FAILURE: the elements of a closure are not available in the interpreters
  -s: 255
  5
  5
  vm: 0
  5
  5
  x64: 0
  5
  5
  x32: 0
  5
  5
  legacy: 0

  $ cat > closure_out.lama <<'EOF'
  > fun make (n) { fun () { n } }
  > var f = make (5);
  > write (f ());
  > write (f[5])
  > EOF
  $ six closure_out
  5
  *** FAILURE: the elements of a closure are not available in the interpreters
  -i: 255
  5
  *** FAILURE: the elements of a closure are not available in the interpreters
  -s: 255
  5
  *** FAILURE: index 5 out of bounds [0, 2)
  vm: 255
  5
  *** FAILURE: index 5 out of bounds [0, 2)
  x64: 255
  5
  *** FAILURE: index 5 out of bounds [0, 2)
  x32: 255
  5
  *** FAILURE: index 5 out of bounds [0, 2)
  legacy: 255

An assignment to an element of a closure is a run-time failure in every mode, whatever the index:

  $ cat > closure_write.lama <<'EOF'
  > fun make (n) { fun () { n } }
  > var f = make (5);
  > write (f ());
  > f[1] := 7
  > EOF
  $ six closure_write
  5
  *** FAILURE: the elements of a closure can not be assigned
  -i: 255
  5
  *** FAILURE: the elements of a closure can not be assigned
  -s: 255
  5
  *** FAILURE: the elements of a closure can not be assigned
  vm: 255
  5
  *** FAILURE: the elements of a closure can not be assigned
  x64: 255
  5
  *** FAILURE: the elements of a closure can not be assigned
  x32: 255
  5
  *** FAILURE: the elements of a closure can not be assigned
  legacy: 255

  $ cat > closure_write_code.lama <<'EOF'
  > fun make (n) { fun () { n } }
  > var f = make (5);
  > write (f ());
  > f[0] := 0
  > EOF
  $ six closure_write_code
  5
  *** FAILURE: the elements of a closure can not be assigned
  -i: 255
  5
  *** FAILURE: the elements of a closure can not be assigned
  -s: 255
  5
  *** FAILURE: the elements of a closure can not be assigned
  vm: 255
  5
  *** FAILURE: the elements of a closure can not be assigned
  x64: 255
  5
  *** FAILURE: the elements of a closure can not be assigned
  x32: 255
  5
  *** FAILURE: the elements of a closure can not be assigned
  legacy: 255

  $ cat > closure_write_out.lama <<'EOF'
  > fun make (n) { fun () { n } }
  > var f = make (5);
  > write (f ());
  > f[5] := 7
  > EOF
  $ six closure_write_out
  5
  *** FAILURE: the elements of a closure can not be assigned
  -i: 255
  5
  *** FAILURE: the elements of a closure can not be assigned
  -s: 255
  5
  *** FAILURE: the elements of a closure can not be assigned
  vm: 255
  5
  *** FAILURE: the elements of a closure can not be assigned
  x64: 255
  5
  *** FAILURE: the elements of a closure can not be assigned
  x32: 255
  5
  *** FAILURE: the elements of a closure can not be assigned
  legacy: 255
