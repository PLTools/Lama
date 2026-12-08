The left side of an assignment must be a reference: a variable, an element, or a parenthesized
expression, an "if", a "case" (or "let") or a sequence whose results are references. Any other left
side is a compile-time error, reported at its start, in the compiler and in the interpreter alike.
The assignment operator ":=" can not be redefined, and no infix operator can be defined at its level
(a new level before or after it is allowed).

  $ run () {
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime $1.lama -o $1 && ./$1; echo "x64: $?"
  >   ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -i $1.lama < /dev/null; echo "-i: $?"
  > }

  $ cat > constant.lama <<'EOF'
  > var x;
  > 1 := 2
  > EOF
  $ run constant
  Error: the left side of ":=" is not a reference at constant.lama:2:1
  x64: 255
  Error: the left side of ":=" is not a reference at constant.lama:2:1
  -i: 255

The minus applies to the element, which is not a reference then:

  $ cat > negated.lama <<'EOF'
  > var a = [1, 2, 3];
  > -a[0] := 5
  > EOF
  $ run negated
  Error: the left side of ":=" is not a reference at negated.lama:2:1
  x64: 255
  Error: the left side of ":=" is not a reference at negated.lama:2:1
  -i: 255

  $ cat > call.lama <<'EOF'
  > fun f () { 1 }
  > write (0);
  >   f () := 3
  > EOF
  $ run call
  Error: the left side of ":=" is not a reference at call.lama:3:3
  x64: 255
  Error: the left side of ":=" is not a reference at call.lama:3:3
  -i: 255

  $ cat > binary.lama <<'EOF'
  > var x = 1, a = [1];
  > x := a[0] + 1 := 2
  > EOF
  $ run binary
  Error: the left side of ":=" is not a reference at binary.lama:2:6
  x64: 255
  Error: the left side of ":=" is not a reference at binary.lama:2:6
  -i: 255

An assignment is not a reference either:

  $ cat > assignment.lama <<'EOF'
  > var x, y;
  > (x := 1) := 2
  > EOF
  $ run assignment
  Error: the left side of ":=" is not a reference at assignment.lama:2:1
  x64: 255
  Error: the left side of ":=" is not a reference at assignment.lama:2:1
  -i: 255

Every branch of an "if" or a "case" must be a reference, and an "if" without "else" is not one:

  $ cat > branch.lama <<'EOF'
  > var x, c = 1;
  > write (if c then x else 1 fi := 2)
  > EOF
  $ run branch
  Error: the left side of ":=" is not a reference at branch.lama:2:8
  x64: 255
  Error: the left side of ":=" is not a reference at branch.lama:2:8
  -i: 255

  $ cat > case_branch.lama <<'EOF'
  > var x, c = 1;
  > case c of 1 -> x | _ -> x.length esac := 2
  > EOF
  $ run case_branch
  Error: the left side of ":=" is not a reference at case_branch.lama:2:1
  x64: 255
  Error: the left side of ":=" is not a reference at case_branch.lama:2:1
  -i: 255

  $ cat > no_else.lama <<'EOF'
  > var x, c = 1;
  > if c then x fi := 2
  > EOF
  $ run no_else
  Error: the left side of ":=" is not a reference at no_else.lama:2:1
  x64: 255
  Error: the left side of ":=" is not a reference at no_else.lama:2:1
  -i: 255

The operand of "lazy" and "eta" extends as far as possible, so the ":=" here belongs to it:

  $ cat > eta.lama <<'EOF'
  > var x, f = eta x := fun (y) { y + 1 };
  > write (f (5));
  > write (x (6))
  > EOF
  $ run eta
  6
  7
  x64: 0
  6
  7
  -i: 0

A left side which starts with a negative number is also read with the number as the operand of the
postfix operators, "(-5).f[0]" here, which is a reference:

  $ cat > negative_number.lama <<'EOF'
  > var a = [1, 2];
  > fun f (x) { a }
  > write (-5.f[0] := 7);
  > write (a[0])
  > EOF
  $ run negative_number
  7
  7
  x64: 0
  7
  7
  -i: 0

Another syntax error is reported as such, after an assignment in the operand of "lazy" or after a
left side which is not a reference alike:

  $ cat > lazy_syntax.lama <<'EOF'
  > var x, l = lazy x := 5;
  > write (1 +)
  > EOF
  $ run lazy_syntax
  Error: "-" expected at lazy_syntax.lama:2:11
  x64: 255
  Error: "-" expected at lazy_syntax.lama:2:11
  -i: 255

  $ cat > syntax_after.lama <<'EOF'
  > var x;
  > x + 1 := 2;
  > write (1 +)
  > EOF
  $ run syntax_after
  Error: "-" expected at syntax_after.lama:3:11
  x64: 255
  Error: "-" expected at syntax_after.lama:3:11
  -i: 255

A "case" on the left side without a matching branch fails as any other:

  $ cat > no_match.lama <<'EOF'
  > var x = 1, c = 5;
  > write (x);
  > case c of 1 -> x esac := 3;
  > write (x)
  > EOF
  $ run no_match
  1
  *** FAILURE: match failure at no_match.lama:3:1, value '5'
  x64: 255
  1
  *** FAILURE: match failure at no_match.lama:3:1, value '5'
  -i: 255

  $ cat > redefine.lama <<'EOF'
  > infix := at := (a, b) { 42 }
  > var x = 1;
  > write (x := 5)
  > EOF
  $ run redefine
  Error: the assignment operator ":=" can not be redefined at redefine.lama:1:7
  x64: 255
  Error: the assignment operator ":=" can not be redefined at redefine.lama:1:7
  -i: 255

  $ cat > redefine_level.lama <<'EOF'
  > public infixl := before + (a, b) { 42 }
  > write (1)
  > EOF
  $ run redefine_level
  Error: the assignment operator ":=" can not be redefined at redefine_level.lama:1:15
  x64: 255
  Error: the assignment operator ":=" can not be redefined at redefine_level.lama:1:15
  -i: 255

  $ cat > at_assign.lama <<'EOF'
  > infix ::= at := (a, b) { a + b }
  > var x = 1;
  > x := 5;
  > write (x)
  > EOF
  $ run at_assign
  Error: an infix operator can not be defined at the level of ":=" at at_assign.lama:1:7
  x64: 255
  Error: an infix operator can not be defined at the level of ":=" at at_assign.lama:1:7
  -i: 255

New levels before and after that of ":=" (as "::=" of the unit Ref):

  $ cat > levels.lama <<'EOF'
  > infixr ::= before := (r, v) { r[0] := v }
  > infixl ## after := (a, b) { a * 10 + b }
  > var x = 1, a = [0];
  > a ::= x := 2 ## 3;
  > write (x);
  > write (a[0]);
  > x := 4 ## 5 ## 6;
  > write (x)
  > EOF
  $ run levels
  23
  23
  456
  x64: 0
  23
  23
  456
  -i: 0
