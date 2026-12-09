The stack of the virtual machine is 3 times the limit of the stack of the process (ulimit -s): a
program recurses at least as deep as when it is compiled to x86-64 code. A function checks when it
is entered that its frame fits in the stack: a deeper recursion fails with "stack overflow" and exit
code 255, as the runtime fails, after the output so far.

  $ cat > sum.lama <<EOF
  > fun sum (n) { if n == 0 then 0 else n + sum (n - 1) fi }
  > write (sum (stringInt (sysargs[1])))
  > EOF
  $ cat > list.lama <<EOF
  > fun mk (n) { if n == 0 then {} else n : mk (n - 1) fi }
  > fun len (l) { case l of {} -> 0 | _ : t -> 1 + len (t) esac }
  > write (len (mk (stringInt (sysargs[1]))))
  > EOF
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -b sum.lama
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -b list.lama
  $ vm () { (ulimit -s 8192 && ../../virtual_machine/lama.exe "$@"); }

With 8 MiB, x86-64 code reaches about 260000 calls of sum, 170000 of mk and len (which collect the
garbage of the list, also on the stack).

  $ vm sum.bc 400000
  80000200000
  $ vm list.bc 400000
  400000
  $ vm sum.bc 10000000
  *** FAILURE: stack overflow
  [255]
  $ vm list.bc 10000000
  *** FAILURE: stack overflow
  [255]
