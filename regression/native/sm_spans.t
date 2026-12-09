The option -dsl dumps the stack machine code as -ds does, each instruction followed by a tab and the
span of the innermost expression that it is compiled from, "line:column-line:column", the end just
after the last token. Here show prints each instruction with its span and the text of the span (the
first line of it, and "..." if it goes on), without the declarations of the units:

  $ lamac () { ../../src/Driver.exe -runtime ../../runtime "$@"; }
  $ show () {
  >   awk -F '\t' 'NR == FNR { src[FNR] = $0; next }
  >     /^(IMPORT|PUBLIC|EXTERN) / { next }
  >     NF == 1 { print; next }
  >     { split($2, p, /[:-]/)
  >       text = p[1] == p[3] ? substr(src[p[1]], p[2], p[4] - p[2]) : substr(src[p[1]], p[2]) " ..."
  >       printf "%-24s %-10s %s\n", $1, $2, text }' "$1.lama" "$1.sml"
  > }

Arithmetic: the operands of each operator, then the operator, whose span is the whole expression; the
blanks and comments around an expression are not in its span. The definition of a variable with its
initial value is an expression of its own, "x = 2":

  $ cat > arith.lama <<'EOF'
  > var x = 2;
  > write ((x + 3) * (* five *) 5 - x / 2)  -- a comment
  > EOF
  $ lamac -s -dsl arith.lama
  24
  $ show arith
  LABEL ("_main")
  BEGIN ("_main", 2, 0, [], [], [{ blab="1"; elab="2"; names=[]; captured=[]; subs=[{ blab="11"; elab="12"; names=[]; captured=[]; subs=[]; }]; }])
  SLABEL ("1")
  LINE (1)                 1:5-1:10   x = 2
  CONST (2)                1:9-1:10   2
  ST (Global ("x"))        1:5-1:10   x = 2
  DROP                     1:5-1:10   x = 2
  LINE (2)                 2:1-2:39   write ((x + 3) * (* five *) 5 - x / 2)
  SLABEL ("11")            2:8-2:15   (x + 3)
  LD (Global ("x"))        2:9-2:10   x
  CONST (3)                2:13-2:14  3
  BINOP ("+")              2:9-2:14   x + 3
  SLABEL ("12")            2:8-2:15   (x + 3)
  CONST (5)                2:29-2:30  5
  BINOP ("*")              2:8-2:30   (x + 3) * (* five *) 5
  LD (Global ("x"))        2:33-2:34  x
  CONST (2)                2:37-2:38  2
  BINOP ("/")              2:33-2:38  x / 2
  BINOP ("-")              2:8-2:38   (x + 3) * (* five *) 5 - x / 2
  CALL ("write", 1, false) 2:1-2:39   write ((x + 3) * (* five *) 5 - x / 2)
  SLABEL ("2")
  END

The code is that of -ds, and the declarations have no span:

  $ lamac -s -ds -dsl arith.lama
  24
  $ cut -f 1 arith.sml | cmp - arith.sm && echo same
  same
  $ grep -v '	' arith.sml | sed 's/ (.*//' | sort -u | tr '\n' ' '; echo
  BEGIN END EXTERN IMPORT LABEL PUBLIC SLABEL 

Calls of a function of the program, of a closure and of a builtin; the prologue and the epilogue of a
function have the span of its definition:

  $ cat > calls.lama <<'EOF'
  > fun add (a, b) { a + b }
  > var f = add;
  > write (add (1, 2));
  > write (f (3, add (4, 5)))
  > EOF
  $ lamac -s -dsl calls.lama
  3
  12
  $ show calls
  LABEL ("_main")
  BEGIN ("_main", 2, 0, [], [], [{ blab="1"; elab="2"; names=[]; captured=[]; subs=[]; }])
  SLABEL ("1")
  LINE (2)                 2:5-2:12   f = add
  CLOSURE ("add", [])      2:9-2:12   add
  ST (Global ("f"))        2:5-2:12   f = add
  DROP                     2:5-2:12   f = add
  LINE (3)                 3:1-3:19   write (add (1, 2))
  CONST (1)                3:13-3:14  1
  CONST (2)                3:16-3:17  2
  CALL ("add", 2, false)   3:8-3:18   add (1, 2)
  CALL ("write", 1, false) 3:1-3:19   write (add (1, 2))
  DROP                     3:1-3:19   write (add (1, 2))
  LINE (4)                 4:1-4:26   write (f (3, add (4, 5)))
  LD (Global ("f"))        4:8-4:9    f
  CONST (3)                4:11-4:12  3
  CONST (4)                4:19-4:20  4
  CONST (5)                4:22-4:23  5
  CALL ("add", 2, false)   4:14-4:24  add (4, 5)
  CALLC (2, false)         4:8-4:25   f (3, add (4, 5))
  CALL ("write", 1, false) 4:1-4:26   write (f (3, add (4, 5)))
  SLABEL ("2")
  END
  LABEL ("add")            1:1-1:25   fun add (a, b) { a + b }
  BEGIN ("add", 2, 0, [], ["a"; "b"], [{ blab="17"; elab="18"; names=[]; captured=[]; subs=[{ blab="20"; elab="21"; names=[]; captured=[]; subs=[]; }]; }]) 1:1-1:25   fun add (a, b) { a + b }
  SLABEL ("17")            1:1-1:25   fun add (a, b) { a + b }
  SLABEL ("20")            1:1-1:25   fun add (a, b) { a + b }
  LINE (1)                 1:18-1:19  a
  LD (Arg (0))             1:18-1:19  a
  LD (Arg (1))             1:22-1:23  b
  BINOP ("+")              1:18-1:23  a + b
  SLABEL ("21")            1:1-1:25   fun add (a, b) { a + b }
  LABEL ("19")             1:1-1:25   fun add (a, b) { a + b }
  SLABEL ("18")            1:1-1:25   fun add (a, b) { a + b }
  END                      1:1-1:25   fun add (a, b) { a + b }

"if" and "elif": the jumps and labels of the expression have its span:

  $ cat > if.lama <<'EOF'
  > var x = read ();
  > if x < 0 then write (0)
  > elif x == 0 then write (1)
  > else write (2) fi
  > EOF
  $ echo 0 | lamac -s -dsl if.lama
   > 1
  $ show if
  LABEL ("_main")
  BEGIN ("_main", 2, 0, [], [], [{ blab="1"; elab="2"; names=[]; captured=[]; subs=[{ blab="21"; elab="22"; names=[]; captured=[]; subs=[]; }; { blab="18"; elab="19"; names=[]; captured=[]; subs=[]; }; { blab="11"; elab="12"; names=[]; captured=[]; subs=[]; }]; }])
  SLABEL ("1")
  LINE (1)                 1:5-1:16   x = read ()
  CALL ("read", 0, false)  1:9-1:16   read ()
  ST (Global ("x"))        1:5-1:16   x = read ()
  DROP                     1:5-1:16   x = read ()
  LINE (2)                 2:4-2:5    x
  LD (Global ("x"))        2:4-2:5    x
  CONST (0)                2:8-2:9    0
  BINOP ("<")              2:4-2:9    x < 0
  CJMP ("z", "8")          2:1-4:18   if x < 0 then write (0) ...
  SLABEL ("11")            2:1-4:18   if x < 0 then write (0) ...
  CONST (0)                2:22-2:23  0
  CALL ("write", 1, false) 2:15-2:24  write (0)
  SLABEL ("12")            2:1-4:18   if x < 0 then write (0) ...
  JMP ("0")                2:1-4:18   if x < 0 then write (0) ...
  LABEL ("8")              2:1-4:18   if x < 0 then write (0) ...
  LINE (3)                 3:6-3:7    x
  LD (Global ("x"))        3:6-3:7    x
  CONST (0)                3:11-3:12  0
  BINOP ("==")             3:6-3:12   x == 0
  CJMP ("z", "15")         2:1-4:18   if x < 0 then write (0) ...
  SLABEL ("18")            2:1-4:18   if x < 0 then write (0) ...
  CONST (1)                3:25-3:26  1
  CALL ("write", 1, false) 3:18-3:27  write (1)
  SLABEL ("19")            2:1-4:18   if x < 0 then write (0) ...
  JMP ("0")                2:1-4:18   if x < 0 then write (0) ...
  LABEL ("15")             2:1-4:18   if x < 0 then write (0) ...
  SLABEL ("21")            2:1-4:18   if x < 0 then write (0) ...
  LINE (4)                 4:6-4:15   write (2)
  CONST (2)                4:13-4:14  2
  CALL ("write", 1, false) 4:6-4:15   write (2)
  SLABEL ("22")            2:1-4:18   if x < 0 then write (0) ...
  JMP ("0")                2:1-4:18   if x < 0 then write (0) ...
  SLABEL ("2")
  LABEL ("0")
  END

"case": the code that matches a value against the patterns has the span of the expression; a branch
binds the names of its pattern:

  $ cat > case.lama <<'EOF'
  > fun len (l) {
  >   case l of
  >     {}     -> 0
  >   | _ : tl -> 1 + len (tl)
  >   esac
  > }
  > write (len ({1, 2, 3}))
  > EOF
  $ lamac -s -dsl case.lama
  3
  $ show case
  LABEL ("_main")
  BEGIN ("_main", 2, 0, [], [], [{ blab="1"; elab="2"; names=[]; captured=[]; subs=[]; }])
  SLABEL ("1")
  LINE (7)                 7:1-7:24   write (len ({1, 2, 3}))
  CONST (1)                7:14-7:15  1
  CONST (2)                7:17-7:18  2
  CONST (3)                7:20-7:21  3
  CONST (0)                7:13-7:22  {1, 2, 3}
  SEXP ("cons", 2)         7:13-7:22  {1, 2, 3}
  SEXP ("cons", 2)         7:13-7:22  {1, 2, 3}
  SEXP ("cons", 2)         7:13-7:22  {1, 2, 3}
  CALL ("len", 1, false)   7:8-7:23   len ({1, 2, 3})
  CALL ("write", 1, false) 7:1-7:24   write (len ({1, 2, 3}))
  SLABEL ("2")
  END
  LABEL ("len")            1:1-6:2    fun len (l) { ...
  BEGIN ("len", 1, 1, [], ["l"], [{ blab="11"; elab="12"; names=[]; captured=[]; subs=[{ blab="14"; elab="15"; names=[]; captured=[]; subs=[{ blab="25"; elab="26"; names=[("tl", 0)]; captured=[]; subs=[{ blab="27"; elab="28"; names=[]; captured=[]; subs=[]; }]; }; { blab="19"; elab="20"; names=[]; captured=[]; subs=[{ blab="21"; elab="22"; names=[]; captured=[]; subs=[]; }]; }]; }]; }]) 1:1-6:2    fun len (l) { ...
  SLABEL ("11")            1:1-6:2    fun len (l) { ...
  SLABEL ("14")            1:1-6:2    fun len (l) { ...
  LINE (2)                 2:8-2:9    l
  LD (Arg (0))             2:8-2:9    l
  DUP                      2:3-5:7    case l of ...
  SLABEL ("19")            2:3-5:7    case l of ...
  CONST (0)                2:3-5:7    case l of ...
  BINOP ("==")             2:3-5:7    case l of ...
  CJMP ("z", "18")         2:3-5:7    case l of ...
  DROP                     2:3-5:7    case l of ...
  SLABEL ("21")            2:3-5:7    case l of ...
  CONST (0)                3:15-3:16  0
  SLABEL ("22")            2:3-5:7    case l of ...
  JMP ("13")               2:3-5:7    case l of ...
  SLABEL ("20")            2:3-5:7    case l of ...
  SLABEL ("25")            2:3-5:7    case l of ...
  LABEL ("18")             2:3-5:7    case l of ...
  DUP                      2:3-5:7    case l of ...
  DUP                      2:3-5:7    case l of ...
  TAG ("cons", 2)          2:3-5:7    case l of ...
  CJMP ("nz", "23")        2:3-5:7    case l of ...
  LABEL ("24")             2:3-5:7    case l of ...
  DROP                     2:3-5:7    case l of ...
  JMP ("16")               2:3-5:7    case l of ...
  LABEL ("23")             2:3-5:7    case l of ...
  DUP                      2:3-5:7    case l of ...
  CONST (0)                2:3-5:7    case l of ...
  ELEM                     2:3-5:7    case l of ...
  DROP                     2:3-5:7    case l of ...
  DUP                      2:3-5:7    case l of ...
  CONST (1)                2:3-5:7    case l of ...
  ELEM                     2:3-5:7    case l of ...
  DROP                     2:3-5:7    case l of ...
  DROP                     2:3-5:7    case l of ...
  DUP                      2:3-5:7    case l of ...
  CONST (1)                2:3-5:7    case l of ...
  ELEM                     2:3-5:7    case l of ...
  ST (Local (0))           2:3-5:7    case l of ...
  DROP                     2:3-5:7    case l of ...
  DROP                     2:3-5:7    case l of ...
  SLABEL ("27")            2:3-5:7    case l of ...
  CONST (1)                4:15-4:16  1
  LINE (4)                 4:19-4:27  len (tl)
  LD (Local (0))           4:24-4:26  tl
  CALL ("len", 1, false)   4:19-4:27  len (tl)
  BINOP ("+")              4:15-4:27  1 + len (tl)
  SLABEL ("28")            2:3-5:7    case l of ...
  SLABEL ("26")            2:3-5:7    case l of ...
  JMP ("13")               2:3-5:7    case l of ...
  LABEL ("16")             2:3-5:7    case l of ...
  FAIL ((2, 3), true)      2:3-5:7    case l of ...
  JMP ("13")               2:3-5:7    case l of ...
  SLABEL ("15")            1:1-6:2    fun len (l) { ...
  LABEL ("13")             1:1-6:2    fun len (l) { ...
  SLABEL ("12")            1:1-6:2    fun len (l) { ...
  END                      1:1-6:2    fun len (l) { ...

A loop "for" with a variable of its own, and an element of an array:

  $ cat > loop.lama <<'EOF'
  > var a = [10, 20, 30], s = 0;
  > for var i; i := 0, i < 3, i := i + 1 do
  >   s := s + a[i]
  > od;
  > write (s)
  > EOF
  $ lamac -s -dsl loop.lama
  60
  $ show loop
  LABEL ("_main")
  BEGIN ("_main", 2, 1, [], [], [{ blab="1"; elab="2"; names=[]; captured=[]; subs=[{ blab="13"; elab="14"; names=[("i", 0)]; captured=[]; subs=[{ blab="24"; elab="25"; names=[]; captured=[]; subs=[]; }]; }]; }])
  SLABEL ("1")
  LINE (1)                 1:5-1:21   a = [10, 20, 30]
  CONST (10)               1:10-1:12  10
  CONST (20)               1:14-1:16  20
  CONST (30)               1:18-1:20  30
  CALL (".array", 3, false) 1:9-1:21   [10, 20, 30]
  ST (Global ("a"))        1:5-1:21   a = [10, 20, 30]
  DROP                     1:5-1:21   a = [10, 20, 30]
  CONST (0)                1:27-1:28  0
  ST (Global ("s"))        1:23-1:28  s = 0
  DROP                     1:23-1:28  s = 0
  SLABEL ("13")            2:1-4:3    for var i; i := 0, i < 3, i := i + 1 do ...
  LINE (2)                 2:12-2:18  i := 0
  CONST (0)                2:17-2:18  0
  ST (Local (0))           2:12-2:18  i := 0
  DROP                     2:12-2:18  i := 0
  JMP ("20")               2:1-4:3    for var i; i := 0, i < 3, i := i + 1 do ...
  FLABEL ("19")            2:1-4:3    for var i; i := 0, i < 3, i := i + 1 do ...
  SLABEL ("24")            2:1-4:3    for var i; i := 0, i < 3, i := i + 1 do ...
  LINE (3)                 3:3-3:16   s := s + a[i]
  LD (Global ("s"))        3:8-3:9    s
  LD (Global ("a"))        3:12-3:13  a
  LD (Local (0))           3:14-3:15  i
  ELEM                     3:12-3:16  a[i]
  BINOP ("+")              3:8-3:16   s + a[i]
  ST (Global ("s"))        3:3-3:16   s := s + a[i]
  DROP                     3:3-3:16   s := s + a[i]
  SLABEL ("25")            2:1-4:3    for var i; i := 0, i < 3, i := i + 1 do ...
  LINE (2)                 2:27-2:37  i := i + 1
  LD (Local (0))           2:32-2:33  i
  CONST (1)                2:36-2:37  1
  BINOP ("+")              2:32-2:37  i + 1
  ST (Local (0))           2:27-2:37  i := i + 1
  DROP                     2:27-2:37  i := i + 1
  LABEL ("20")             2:1-4:3    for var i; i := 0, i < 3, i := i + 1 do ...
  LD (Local (0))           2:20-2:21  i
  CONST (3)                2:24-2:25  3
  BINOP ("<")              2:20-2:25  i < 3
  CJMP ("nz", "19")        2:1-4:3    for var i; i := 0, i < 3, i := i + 1 do ...
  SLABEL ("14")            2:1-4:3    for var i; i := 0, i < 3, i := i + 1 do ...
  LINE (5)                 5:1-5:10   write (s)
  LD (Global ("s"))        5:8-5:9    s
  CALL ("write", 1, false) 5:1-5:10   write (s)
  SLABEL ("2")
  END

A lambda, which captures a variable: the code that makes the closure has the span of the lambda, and
so do the prologue and the epilogue of its function:

  $ cat > lambda.lama <<'EOF'
  > var k = 3;
  > var g = fun (x) { x * k };
  > write (g (2))
  > EOF
  $ lamac -s -dsl lambda.lama
  6
  $ show lambda
  LABEL ("_main")
  BEGIN ("_main", 2, 0, [], [], [{ blab="1"; elab="2"; names=[]; captured=[]; subs=[]; }])
  SLABEL ("1")
  LINE (1)                 1:5-1:10   k = 3
  CONST (3)                1:9-1:10   3
  ST (Global ("k"))        1:5-1:10   k = 3
  DROP                     1:5-1:10   k = 3
  LINE (2)                 2:5-2:26   g = fun (x) { x * k }
  CLOSURE ("_lambda0", []) 2:9-2:26   fun (x) { x * k }
  ST (Global ("g"))        2:5-2:26   g = fun (x) { x * k }
  DROP                     2:5-2:26   g = fun (x) { x * k }
  LINE (3)                 3:1-3:14   write (g (2))
  LD (Global ("g"))        3:8-3:9    g
  CONST (2)                3:11-3:12  2
  CALLC (1, false)         3:8-3:13   g (2)
  CALL ("write", 1, false) 3:1-3:14   write (g (2))
  SLABEL ("2")
  END
  LABEL ("_lambda0")       2:9-2:26   fun (x) { x * k }
  BEGIN ("_lambda0", 1, 0, [], ["x"], [{ blab="12"; elab="13"; names=[]; captured=[]; subs=[{ blab="15"; elab="16"; names=[]; captured=[]; subs=[]; }]; }]) 2:9-2:26   fun (x) { x * k }
  SLABEL ("12")            2:9-2:26   fun (x) { x * k }
  SLABEL ("15")            2:9-2:26   fun (x) { x * k }
  LINE (2)                 2:19-2:20  x
  LD (Arg (0))             2:19-2:20  x
  LD (Global ("k"))        2:23-2:24  k
  BINOP ("*")              2:19-2:24  x * k
  SLABEL ("16")            2:9-2:26   fun (x) { x * k }
  LABEL ("14")             2:9-2:26   fun (x) { x * k }
  SLABEL ("13")            2:9-2:26   fun (x) { x * k }
  END                      2:9-2:26   fun (x) { x * k }

Assignments: the store is the code of the assignment, the reference is evaluated first (an element,
or a branch of a conditional), then the value:

  $ cat > assign.lama <<'EOF'
  > var x, y, a = [0, 0];
  > x := y := 1;
  > a[x] := 2;
  > (if x then a[0] else y fi) := x + 4;
  > write (a[0] + a[1] + y)
  > EOF
  $ lamac -s -dsl assign.lama
  8
  $ show assign
  LABEL ("_main")
  BEGIN ("_main", 2, 0, [], [], [{ blab="1"; elab="2"; names=[]; captured=[]; subs=[{ blab="19"; elab="20"; names=[]; captured=[]; subs=[{ blab="30"; elab="31"; names=[]; captured=[]; subs=[]; }; { blab="23"; elab="24"; names=[]; captured=[]; subs=[]; }]; }]; }])
  SLABEL ("1")
  LINE (1)                 1:11-1:21  a = [0, 0]
  CONST (0)                1:16-1:17  0
  CONST (0)                1:19-1:20  0
  CALL (".array", 2, false) 1:15-1:21  [0, 0]
  ST (Global ("a"))        1:11-1:21  a = [0, 0]
  DROP                     1:11-1:21  a = [0, 0]
  LINE (2)                 2:1-2:12   x := y := 1
  CONST (1)                2:11-2:12  1
  ST (Global ("y"))        2:6-2:12   y := 1
  ST (Global ("x"))        2:1-2:12   x := y := 1
  DROP                     2:1-2:12   x := y := 1
  LINE (3)                 3:1-3:2    a
  LD (Global ("a"))        3:1-3:2    a
  LD (Global ("x"))        3:3-3:4    x
  CONST (2)                3:9-3:10   2
  STA                      3:1-3:10   a[x] := 2
  DROP                     3:1-3:10   a[x] := 2
  SLABEL ("19")            4:1-4:36   (if x then a[0] else y fi) := x + 4
  LINE (4)                 4:5-4:6    x
  LD (Global ("x"))        4:5-4:6    x
  CJMP ("z", "22")         4:1-4:36   (if x then a[0] else y fi) := x + 4
  SLABEL ("23")            4:1-4:36   (if x then a[0] else y fi) := x + 4
  LD (Global ("a"))        4:12-4:13  a
  CONST (0)                4:14-4:15  0
  LD (Global ("x"))        4:31-4:32  x
  CONST (4)                4:35-4:36  4
  BINOP ("+")              4:31-4:36  x + 4
  STA                      4:1-4:36   (if x then a[0] else y fi) := x + 4
  SLABEL ("24")            4:1-4:36   (if x then a[0] else y fi) := x + 4
  JMP ("18")               4:1-4:36   (if x then a[0] else y fi) := x + 4
  LABEL ("22")             4:1-4:36   (if x then a[0] else y fi) := x + 4
  SLABEL ("30")            4:1-4:36   (if x then a[0] else y fi) := x + 4
  LD (Global ("x"))        4:31-4:32  x
  CONST (4)                4:35-4:36  4
  BINOP ("+")              4:31-4:36  x + 4
  ST (Global ("y"))        4:1-4:36   (if x then a[0] else y fi) := x + 4
  SLABEL ("31")            4:1-4:36   (if x then a[0] else y fi) := x + 4
  JMP ("18")               4:1-4:36   (if x then a[0] else y fi) := x + 4
  SLABEL ("20")            4:1-4:36   (if x then a[0] else y fi) := x + 4
  LABEL ("18")             4:1-4:36   (if x then a[0] else y fi) := x + 4
  DROP                     4:1-4:36   (if x then a[0] else y fi) := x + 4
  LINE (5)                 5:1-5:24   write (a[0] + a[1] + y)
  LD (Global ("a"))        5:8-5:9    a
  CONST (0)                5:10-5:11  0
  ELEM                     5:8-5:12   a[0]
  LD (Global ("a"))        5:15-5:16  a
  CONST (1)                5:17-5:18  1
  ELEM                     5:15-5:19  a[1]
  BINOP ("+")              5:8-5:19   a[0] + a[1]
  LD (Global ("y"))        5:22-5:23  y
  BINOP ("+")              5:8-5:23   a[0] + a[1] + y
  CALL ("write", 1, false) 5:1-5:24   write (a[0] + a[1] + y)
  SLABEL ("2")
  END

An infix operator defined in the program: its function has the span of the definition, and an
expression with the operator calls it:

  $ cat > infix.lama <<'EOF'
  > infixl +++ after + (a, b) { a * 10 + b }
  > write (1 +++ 2 +++ 3)
  > EOF
  $ lamac -s -dsl infix.lama
  123
  $ show infix
  LABEL ("_main")
  BEGIN ("_main", 2, 0, [], [], [{ blab="1"; elab="2"; names=[]; captured=[]; subs=[]; }])
  SLABEL ("1")
  LINE (2)                 2:1-2:22   write (1 +++ 2 +++ 3)
  LINE (1)                 2:8-2:21   1 +++ 2 +++ 3
  CONST (1)                2:8-2:9    1
  CONST (2)                2:14-2:15  2
  CALL ("i__Infix_434343", 2, false) 2:8-2:15   1 +++ 2
  CONST (3)                2:20-2:21  3
  CALL ("i__Infix_434343", 2, false) 2:8-2:21   1 +++ 2 +++ 3
  CALL ("write", 1, false) 2:1-2:22   write (1 +++ 2 +++ 3)
  SLABEL ("2")
  END
  LABEL ("i__Infix_434343") 1:1-1:41   infixl +++ after + (a, b) { a * 10 + b }
  BEGIN ("i__Infix_434343", 2, 0, [], ["a"; "b"], [{ blab="8"; elab="9"; names=[]; captured=[]; subs=[{ blab="11"; elab="12"; names=[]; captured=[]; subs=[]; }]; }]) 1:1-1:41   infixl +++ after + (a, b) { a * 10 + b }
  SLABEL ("8")             1:1-1:41   infixl +++ after + (a, b) { a * 10 + b }
  SLABEL ("11")            1:1-1:41   infixl +++ after + (a, b) { a * 10 + b }
  LINE (1)                 1:29-1:30  a
  LD (Arg (0))             1:29-1:30  a
  CONST (10)               1:33-1:35  10
  BINOP ("*")              1:29-1:35  a * 10
  LD (Arg (1))             1:38-1:39  b
  BINOP ("+")              1:29-1:39  a * 10 + b
  SLABEL ("12")            1:1-1:41   infixl +++ after + (a, b) { a * 10 + b }
  LABEL ("10")             1:1-1:41   infixl +++ after + (a, b) { a * 10 + b }
  SLABEL ("9")             1:1-1:41   infixl +++ after + (a, b) { a * 10 + b }
  END                      1:1-1:41   infixl +++ after + (a, b) { a * 10 + b }

The dump is written in every mode but -i, as that of -ds:

  $ for m in -i -b -c; do rm -f arith.sml; lamac $m -dsl arith.lama; test -f arith.sml && echo "$m: arith.sml"; done
  24
  -b: arith.sml
  -c: arith.sml
