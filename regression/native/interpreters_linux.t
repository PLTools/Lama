The built-in operators other than "==" take integers. The x86-64 code does not check their operands
(it computes with the addresses of the references); the VM calls the function of the runtime for an
operator, which a program calls in every mode when it takes the operator as a value, and which
checks them. The interpreters compute as these functions do, with the same messages (they used to
fail with an OCaml exception):

  $ run () {
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -b $1.lama && ../../virtual_machine/lama.exe $1.bc; echo "-b: $?"
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -s $1.lama < /dev/null; echo "-s: $?"
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -i $1.lama < /dev/null; echo "-i: $?"
  > }

  $ cat > op_add.lama <<'EOF'
  > var s = "ab";
  > write (s == s);
  > write (s + 1)
  > EOF
  $ run op_add
  1
  *** FAILURE: unboxed value expected in captured +:1
  -b: 255
  1
  *** FAILURE: unboxed value expected in captured +:1
  -s: 255
  1
  *** FAILURE: unboxed value expected in captured +:1
  -i: 255
  $ cat > op_ne.lama <<'EOF'
  > var s = "ab";
  > write (s == "ab");
  > write (s != s)
  > EOF
  $ run op_ne
  0
  *** FAILURE: unboxed value expected in captured !=:1
  -b: 255
  0
  *** FAILURE: unboxed value expected in captured !=:1
  -s: 255
  0
  *** FAILURE: unboxed value expected in captured !=:1
  -i: 255
  $ cat > op_and.lama <<'EOF'
  > write (1 < 2);
  > write (1 && [])
  > EOF
  $ run op_and
  1
  *** FAILURE: unboxed value expected in captured &&:2
  -b: 255
  1
  *** FAILURE: unboxed value expected in captured &&:2
  -s: 255
  1
  *** FAILURE: unboxed value expected in captured &&:2
  -i: 255

A recursion too deep for the stack is a failure in the VM and in the interpreter of the source,
which used to fail with an OCaml exception (the x86-64 code is killed by the system, and the stack
machine keeps its stack in the heap, as large as the heap):

  $ cat > deep.lama <<'EOF'
  > fun f (n) { if n then f (n - 1) + 1 else 0 fi }
  > write (1);
  > write (f (10000000))
  > EOF
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -b deep.lama
  $ (ulimit -s 8192 && ../../virtual_machine/lama.exe deep.bc); echo "-b: $?"
  1
  *** FAILURE: stack overflow
  -b: 255
  $ (ulimit -s 8192 && ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -i deep.lama < /dev/null); echo "-i: $?"
  1
  *** FAILURE: stack overflow
  -i: 255
