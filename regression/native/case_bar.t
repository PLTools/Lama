With custom infix operators "|" and "->", "| pattern ->" always starts the next branch of a case
expression, and is never an application of "|": outside a case expression too, so such an operand
of "|" has to be parenthesized. The parser is the same for every mode.

  $ cat > bar.lama <<'END'
  > infix | at + (a, b) { a * 10 + b }
  > infix -> at + (a, b) { a * 100 + b }
  > write (2 | 3 -> 4)
  > END
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -b bar.lama
  Error: "," expected at bar.lama:3:10
  [255]
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -i bar.lama < /dev/null
  Error: "," expected at bar.lama:3:10
  [255]
  $ cat > bar2.lama <<'END'
  > infix | at + (a, b) { a * 10 + b }
  > infix -> at + (a, b) { a * 100 + b }
  > write (2 | (3 -> 4))
  > END
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -i bar2.lama < /dev/null
  324
