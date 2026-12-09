The legacy runtime of x86-32 (-m32-legacy) behaves as the shared runtime does (-32), built on Linux
only. Each program runs with both, with the input in the file NAME.in if there is one: the output of
the legacy one is shown, and the difference from the output of the shared one, if any.

  $ run () {
  >   in=/dev/null; if [ -f $1.in ]; then in=$1.in; fi
  >   ../../src/Driver.exe -32 -runtime ../../runtime/x32 -I ../../runtime/x32 $1.lama -o $1-x32 && ./$1-x32 < $in > $1-x32.out 2>&1; echo "exit $?" >> $1-x32.out
  >   ../../src/Driver.exe -m32-legacy -runtime ../../runtime32 -I ../../runtime32 $1.lama -o $1 && ./$1 < $in > $1.out 2>&1; echo "exit $?" >> $1.out
  >   cat $1.out; diff $1-x32.out $1.out
  > }

Strings with zero bytes keep all their bytes when they are concatenated, cut, cloned, formatted,
hashed and written to a file, and when the collector moves them (here after 1 GiB of allocations,
which fill the first space of the legacy collector):

  $ cat > zero.lama <<'END'
  > fun zero (s, i) { s[i] := 0; s }
  > var a = zero ("axc", 1), b = a ++ a, i;
  > printf ("%d %d %d\n", length (b), b[4], b[5]);
  > printf ("%d %d\n", length (substring (b, 1, 4)), substring (b, 1, 4)[2]);
  > printf ("%d %d\n", length (clone (a)), clone (a)[2]);
  > printf ("%d\n", length (sprintf ("%c%c", 0, 65)));
  > printf ("%d\n", hash (a) == hash (zero ("axd", 1)));
  > fwrite ("zero.bin", a);
  > printf ("%d\n", compare (fread ("zero.bin"), a));
  > for i := 0, i < 12, i := i + 1 do makeString (100000000) od;
  > printf ("%d %d %d\n", length (a), a[1], a[2])
  > END
  $ run zero
  6 0 99
  4 97
  3 99
  2
  0
  0
  3 0 99
  exit 0

regexpMatch accepts a match at the position only, which it finds in a time independent of the rest of
the subject, and a position outside the subject is a failure:

  $ cat > regexp.lama <<'END'
  > var r = regexp ("[0-9]+");
  > printf ("%d %d %d %d\n", regexpMatch (r, "a12b", 0), regexpMatch (r, "a12b", 1), regexpMatch (r, "a12b", 2), regexpMatch (r, "a12b", 4));
  > regexpMatch (r, "a12b", 5)
  > END
  $ run regexp
  -1 2 1 -1
  *** FAILURE: regexpMatch: position out of bounds (position=5, subject length=4)
  exit 255

A value that is not a string where a function expects one, an integer or a reference to another
value, is a failure:

  $ for e in 'failure (5)' 'assert (0, 5)' 'printf ([1])' 'sprintf (5)' 'tagHash (5)' 'stringInt (5)' 'getEnv (5)' 'system (5)' 'regexp (5)' 'regexp ([1])' '"a" ++ 5' 'fopen ("a", 5)'; do printf '%s\n' "$e" > str.lama; run str; done
  *** FAILURE: string value expected in failure:1
  exit 255
  *** FAILURE: string value expected in assert:2
  exit 255
  *** FAILURE: string value expected in printf:1
  exit 255
  *** FAILURE: string value expected in sprintf:1
  exit 255
  *** FAILURE: string value expected in tagHash
  exit 255
  *** FAILURE: string value expected in stringInt
  exit 255
  *** FAILURE: string value expected in getEnv
  exit 255
  *** FAILURE: string value expected in system
  exit 255
  *** FAILURE: string value expected in regexp
  exit 255
  *** FAILURE: string value expected in regexp
  exit 255
  *** FAILURE: string value expected in ++:2
  exit 255
  *** FAILURE: string value expected in fopen:2
  exit 255

The subtraction passed as a value names its second argument when only the first one is a reference
(the division and the remainder by zero passed as values are in stdlib/regression/test55 and
test56):

  $ cat > minus.lama <<'END'
  > var m = infix -;
  > m ("a", 1)
  > END
  $ run minus
  *** FAILURE: boxed value expected in captured -:2
  exit 255

write, enableGC and disableGC return 0, as printf, fprintf, fclose and fwrite do (see
stdlib/regression/test61):

  $ cat > zeros.lama <<'END'
  > printf ("%s\n", [write (1), enableGC (), disableGC (), enableGC ()].string)
  > END
  $ run zeros
  1
  [0, 0, 0, 0]
  exit 0

An element selection or assignment out of bounds is a failure, also with a negative index, for an
array, a string and an S-expression, and in fst, snd, hd and tl (see also regression/test163):

  $ for e in 'write ([1, 2][2])' 'write ("ab"[-1])' 'write (A (1)[1])' 'write ([1, 2][1000000])' 'write ([][0])' 'var a = [1]; a[1] := 2' 'var s = "ab"; s[2] := 3' 'var s = [1, 2]; s[-1] := 3' 'var s = A (1, 2); s[2] := 3' 'write (snd ([1]))' 'write (tl (A (1)))' 'write (fst ([]))' 'write (hd (Nil))'; do printf '%s\n' "$e" > index.lama; run index; done
  *** FAILURE: index 2 out of bounds [0, 2)
  exit 255
  *** FAILURE: index -1 out of bounds [0, 2)
  exit 255
  *** FAILURE: index 1 out of bounds [0, 1)
  exit 255
  *** FAILURE: index 1000000 out of bounds [0, 2)
  exit 255
  *** FAILURE: index 0 out of bounds [0, 0)
  exit 255
  *** FAILURE: index 1 out of bounds [0, 1)
  exit 255
  *** FAILURE: index 2 out of bounds [0, 2)
  exit 255
  *** FAILURE: index -1 out of bounds [0, 2)
  exit 255
  *** FAILURE: index 2 out of bounds [0, 2)
  exit 255
  *** FAILURE: index 1 out of bounds [0, 1)
  exit 255
  *** FAILURE: index 1 out of bounds [0, 1)
  exit 255
  *** FAILURE: index 0 out of bounds [0, 0)
  exit 255
  *** FAILURE: index 0 out of bounds [0, 0)
  exit 255

The collector unmaps the whole of a space when it leaves it: here 4 GB of allocations make it
collect the heap at least three times, each time into a fresh space of 1 GiB:

  $ cat > spaces.lama <<'END'
  > var i, s, n = 0;
  > for i := 0, i < 40, i := i + 1 do
  >   s := makeString (100000000);
  >   n := n + s.length / 1000000
  > od;
  > write (n)
  > END
  $ run spaces
  4000
  exit 0

clone of an integer leaves the stack to the collector as it was: a collection later scans the whole
stack and finds the array in a frame below the one of the call of clone:

  $ cat > clone.lama <<'END'
  > fun f (n) {
  >   if n == 0 then
  >     var s = [1, 2, 3], i;
  >     for i := 0, i < 12, i := i + 1 do makeString (100000000) od;
  >     s
  >   else f (n - 1) fi
  > }
  > fun g () { clone (5) }
  > var x = g (), s = f (10);
  > printf ("%d %s\n", x, s.string)
  > END
  $ run clone
  5 [1, 2, 3]
  exit 0

printf, sprintf, fprintf, failure and assert untag their variadic arguments, each once, also when the
format refers to them by their positions and uses one twice; the words after the arguments are the
caller's, as the variable x of f here:

  $ cat > positions.lama <<'END'
  > fun f () { var x = 7; printf ("%1$d %1$d\n", 5); x }
  > printf ("%2$d %1$d %2$d\n", 1, 2);
  > write (f ());
  > printf ("%s\n", sprintf ("%2$s %1$d %2$s", 4, "six"));
  > assert (0, "%2$d %1$d %2$d\n", 7, 8)
  > END
  $ run positions
  2 1 2
  5 5
  7
  six 4 six
  *** FAILURE: 8 7 8
  exit 255

The collector, which may run in sprintf, does not see the integer arguments of sprintf untagged: it
would take one for a pointer to an object if it fell into the heap. Here the untagged integer is the
address of an element of an array a, which a collection in sprintf corrupted (the program computes
the addresses in the heap of the legacy runtime, so it runs with this one only; the first line says
that the heap was collected in sprintf):

  $ cat > untagged.lama <<'END'
  > -- the number of the hexadecimal digits s[from .. to)
  > fun hexval (s, from, to) {
  >   var v = 0, i, c;
  >   for i := from, i < to, i := i + 1 do
  >     c := s[i];
  >     v := v * 16 + (if c >= 'a' then c - 'a' + 10 else c - '0' fi)
  >   od;
  >   v
  > }
  > -- the address of x as [address / 16, address % 16]
  > fun addr (x) { var s = sprintf ("%08x", x); [hexval (s, 0, 7), hexval (s, 7, 8)] }
  > -- allocates n bytes in strings of at most 256 MiB, with a header word and a zero byte each
  > fun fill (n) {
  >   var a = makeArray (5), i;
  >   for i := 0, n > 268435456, i := i + 1 do a[i] := makeString (268435448); n := n - 268435456 od;
  >   a[i] := makeString (n - 8);
  >   a
  > }
  > -- the start of the heap / 16: the first objects are in its first page; 0xC0000000 / 16
  > var begin = addr ([0])[0] / 256 * 256, top = 201326592;
  > fun test () {
  >   var a, aa, n, cur, was, now, s;
  >   -- the allocation goes on above 0xC0000000: an integer can be untagged into an address there
  >   if begin < top then fill ((top - begin) * 16) fi;
  >   a := [1, 2, 3];
  >   aa := addr (a);
  >   -- the address of a[1] as a signed 32-bit integer: a + 4 - 2^32
  >   n := (aa[0] - top) * 16 + aa[1] + 4 - 1073741823 - 1;
  >   -- the heap, 1 GiB, is filled up to a few hundred bytes before its end
  >   cur := addr ([0]);
  >   fill ((begin + 67108864 - cur[0]) * 16 - cur[1] - 400);
  >   was := addr (a);
  >   -- the result does not fit: the heap is collected in sprintf, which has n among its arguments
  >   s := sprintf ("%d %1000d", n, 0);
  >   now := addr (a);
  >   printf ("collected in sprintf: %d\n", was[0] != now[0]);
  >   printf ("%s\n", a.string)
  > }
  > test ()
  > END
  $ ../../src/Driver.exe -m32-legacy -runtime ../../runtime32 -I ../../runtime32 untagged.lama -o untagged && ./untagged
  collected in sprintf: 1
  [1, 2, 3]


hash gives the values of the shared runtime, so that a hash table of the standard library has the
same layout (see stdlib/regression/test07):

  $ cat > hash.lama <<'END'
  > printf ("%d %d %d %d %d\n", hash (1), hash (-1), hash ("abc"), hash ([1, 2, 3]), hash (A (1, "x")));
  > printf ("%d %d\n", hash ("ab") == hash ("ac"), hash ({1, 2}) == hash ({1, 3}))
  > END
  $ run hash
  259003 2862738 1948526 2113115 2680419
  0 0
  exit 0
  1c1
  < 259003 2862738 1948526 2113115 2543369
  ---
  > 259003 2862738 1948526 2113115 2680419
  [1]

A negative length for makeArray, makeString and substring, a negative position for substring and a
position of matchSubString outside the subject are failures:

  $ for e in 'makeArray (-1)' 'makeString (-1)' 'substring ("abc", -1, 1)' 'substring ("abc", 1, -1)' 'substring ("abc", 2, 2)' 'write (matchSubString ("abc", "c", 2))' 'matchSubString ("abc", "a", 4)' 'matchSubString ("abc", "a", -1)' 'write (makeString (3)[2])'; do printf '%s\n' "$e" > bounds.lama; run bounds; done
  *** FAILURE: makeArray: negative length -1
  exit 255
  *** FAILURE: makeString: negative length -1
  exit 255
  *** FAILURE: substring: index out of bounds (position=-1, length=1, subject length=3)
  exit 255
  *** FAILURE: substring: index out of bounds (position=1, length=-1, subject length=3)
  exit 255
  *** FAILURE: substring: index out of bounds (position=2, length=2, subject length=3)
  exit 255
  1
  exit 0
  *** FAILURE: matchSubString: position out of bounds (position=4, subject length=3)
  exit 255
  *** FAILURE: matchSubString: position out of bounds (position=-1, subject length=3)
  exit 255
  0
  exit 0

readLine reads every line, also an empty one, and the last one without a newline; fexists closes the
file it opens, here 3000 times while a process can open 64 files; fopen names the file it cannot
open:

  $ printf 'line 1\n\nline 3\nlast' > lines.in
  $ cat > lines.lama <<'END'
  > var l, n = 0;
  > do l := readLine (); n := n + 1; printf ("%s\n", l.string) while l != 0 && n < 8 od
  > END
  $ run lines
  "line 1"
  ""
  "line 3"
  "last"
  0
  exit 0
  $ cat > exists.lama <<'END'
  > var i, n = 0;
  > for i := 0, i < 3000, i := i + 1 do n := n + fexists ("exists.lama") od;
  > write (n)
  > END
  $ (ulimit -n 64; run exists)
  3000
  exit 0
  $ cat > open.lama <<'END'
  > fopen ("no/such/file", "r")
  > END
  $ run open
  *** FAILURE: fopen ("no/such/file", "r"): No such file or directory
  exit 255

A string or an array longer than its header can say is a failure (the legacy runtime made it with
another length):

  $ for e in 'write (length (makeString (536870912)))' 'write (length (makeArray (536870912)))' 'var s = makeString (270000000); write (length (s ++ s))'; do printf '%s\n' "$e" > long.lama; run long; done
  *** FAILURE: string of length 536870912 is too large
  exit 255
  *** FAILURE: array of length 536870912 is too large
  exit 255
  *** FAILURE: string of length 540000000 is too large
  exit 255

read takes all the digits of an integer, however many there are:

  $ printf -- '-0000000000000000000000000000000000000000000000000000000000000000000012\n12345678901234567890123456789012345678901234567890123456789012345678901\n' > digits.in
  $ cat > digits.lama <<'END'
  > write (read ());
  > write (read ())
  > END
  $ run digits
   > -12
   > *** FAILURE: read: integer 12345678901234567890123456789012345678901234567890123456789012345678901 is out of range
  exit 255

The collector compares the room left in its space with the size of an allocation, not their
addresses: the first space of 1 GiB ends near the end of the address space of a 32-bit process, and
the address of the end of a large object there wrapped around, so the object did not seem to go past
the end of the space. Here a string of 500 MB does not fit after 750 MB of garbage (the program
runs with the legacy runtime only, as with -32 it fills 1.25 GB; it prints the same there):

  $ cat > wrap.lama <<'END'
  > fun garbage () { makeString (250000000); makeString (250000000); makeString (250000000); 0 }
  > var d;
  > garbage ();
  > d := makeString (500000000);
  > d[400000000] := 1;
  > d[499999999] := 2;
  > printf ("%d %d %d\n", length (d), d[400000000], d[499999999])
  > END
  $ ../../src/Driver.exe -m32-legacy -runtime ../../runtime32 -I ../../runtime32 wrap.lama -o wrap && ./wrap
  500000000 1 2

The closure of ":" fills the cell it makes with its arguments as the collector updates them, when a
collection makes room for the cell. It passed them to Bsexp, whose copies the collector did not
see. Here the heap is filled up to 1 MB before its end with garbage, and then with the cells of a
list made by the closure (the program computes the addresses in the heap of the legacy runtime, so
it runs with this one only):

  $ cat > cons.lama <<'END'
  > -- the number of the hexadecimal digits s[from .. to)
  > fun hexval (s, from, to) {
  >   var v = 0, i, c;
  >   for i := from, i < to, i := i + 1 do
  >     c := s[i];
  >     v := v * 16 + (if c >= 'a' then c - 'a' + 10 else c - '0' fi)
  >   od;
  >   v
  > }
  > -- the address of x as [address / 16, address % 16]
  > fun addr (x) { var s = sprintf ("%08x", x); [hexval (s, 0, 7), hexval (s, 7, 8)] }
  > -- allocates n bytes in strings of at most 256 MiB, with a header word and a zero byte each
  > fun fill (n) {
  >   var a = makeArray (5), i;
  >   for i := 0, n > 268435456, i := i + 1 do a[i] := makeString (268435448); n := n - 268435456 od;
  >   a[i] := makeString (n - 8);
  >   a
  > }
  > fun len (l, n) { case l of {} -> n | _ : t -> len (t, n + 1) esac }
  > -- the start of the heap / 16: the first objects are in its first page
  > var begin = addr ([0])[0] / 256 * 256, cons = infix :, cur, l = {}, i;
  > -- the heap, 1 GiB, is filled up to 1 MB before its end, with garbage
  > cur := addr ([0]);
  > fill ((begin + 67108864 - cur[0]) * 16 - cur[1] - 1000000);
  > -- then the cells of the list fill it up, and the heap is collected in a call of the closure of ":"
  > for i := 0, i < 100000, i := i + 1 do l := cons (i, l) od;
  > printf ("%d %s\n", len (l, 0), string (substring (l.string, 0, 20)))
  > END
  $ ../../src/Driver.exe -m32-legacy -runtime ../../runtime32 -I ../../runtime32 cons.lama -o cons && ./cons
  100000 "{99999, 99998, 99997"

The collector copies a long list or chain of S-expressions without overflowing the C stack: it
copied the fields of an object by a recursive call. Here they survive a collection after 1.2 GB of
garbage:

  $ cat > chains.lama <<'END'
  > fun list (n) { var l = {}, i; for i := 0, i < n, i := i + 1 do l := i : l od; l }
  > fun chain (n) { var l = Nil, i; for i := 0, i < n, i := i + 1 do l := Cons (i, l) od; l }
  > fun len (l, n) { case l of {} -> n | _ : t -> len (t, n + 1) esac }
  > fun clen (l, n) { case l of Nil -> n | Cons (_, t) -> clen (t, n + 1) esac }
  > var l = list (300000), c = chain (300000), i;
  > for i := 0, i < 12, i := i + 1 do makeString (100000000) od;
  > printf ("%d %d %d\n", len (l, 0), clen (c, 0), l[0])
  > END
  $ run chains
  300000 300000 299999
  exit 0
