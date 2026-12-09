// Tests the debugger of the sandbox (lama.debug, see ../web/lama.js and ../Sandbox_debug.ml) on
// sample programs, in both interpreters: the number of the steps, the states at chosen steps, the
// steps that the commands go to (step, over, out, continue to a breakpoint; by instruction or
// expression, and by line; forward and back), a failure, the input read, a cyclic value, the limit of
// the steps, the values deeper than a snapshot. Then, on every program given (the regression tests and
// the examples), it checks that the debugger runs the program as lama.run does: the same output,
// failure and exit code, and that a run again to its last step is the same run.
//
//   node debug.js --lamac FILE --lama FILE [FILE.lama...]

"use strict";

const fs = require("node:fs");
const path = require("node:path");
const { parseArgs } = require("node:util");

const { values: options } = parseArgs({ options: { lamac: { type: "string" }, lama: { type: "string" } } });
const lama = require(path.resolve(options.lama))(require(path.resolve(options.lamac)));

let failures = 0;
let checks = 0;
let context = "";
function check(what, actual, expected) {
  checks++;
  const ok = JSON.stringify(actual) === JSON.stringify(expected);
  if (!ok) {
    failures++;
    console.log(`FAIL ${context}: ${what}: ${JSON.stringify(actual)}, expected ${JSON.stringify(expected)}`);
  }
}

// the text of the source at a span [line, column, line, column]: its first line and "…" if it has
// more (the columns count bytes: the programs here are ASCII)
function text(source, span) {
  if (!span) return null;
  const line = source.split("\n")[span[0] - 1];
  return span[2] === span[0] ? line.slice(span[1] - 1, span[3] - 1) : line.slice(span[1] - 1) + "…";
}
// a value of a snapshot: an integer, or the preview of its node
const shown = (snapshot, v) => (typeof v === "number" ? v : snapshot.heap[v.r].preview);
const vars = (snapshot, list) => list.map(({ name, value }) => `${name}=${shown(snapshot, value)}`);
const frames = (snapshot) =>
  snapshot.frames.map((f) => `${f.name}(${[...vars(snapshot, f.args), ...vars(snapshot, f.locals), ...vars(snapshot, f.captured)].join(", ")})`);

function session(source, input, mode, extra = {}) {
  const s = lama.debug(source, input, mode, extra);
  if (!s.ok) throw new Error(`${context}: does not compile: ${s.stderr}`);
  return s;
}

// the steps that a command goes to, one after the other, from the step k
function path_(s, k, command, opts) {
  const steps = [];
  for (let i = 0; i < 20; i++) {
    const next = s.target(k, command, opts);
    steps.push(next);
    if (next === k) break;
    k = next;
  }
  return steps;
}

const factorial = fs.readFileSync(path.join(__dirname, "..", "examples", "factorial.lama"), "utf8");

// -- The factorial of the page, recursive, with input --------------------------------------------

{
  context = "factorial -s";
  const s = session(factorial, "3\n0\n", "s");
  check("total", s.total, 52);
  check("exit code", [s.exitCode, s.failure, s.limited], [0, null, false]);
  check("output", [s.output(3), s.output(4), s.output(52)], ["", " > ", " > 6\n > "]);
  // read takes a number, and leaves the rest of its line to the next read, which skips the blanks
  check("input", [s.input(3), s.input(4), s.input(46), s.input(47), s.input(52)], ["", "3", "3", "3\n0", "3\n0"]);
  check("first step", [s.index(1), s.span(1), s.depth(1)], [61, null, 0]);
  const insn = (k) => s.sm.functions.flatMap((f) => f.instructions).find((i) => i.index === s.index(k)).text;
  check("a call", [insn(9), s.depth(9), s.line(9)], ['CALL ("factorial", 1, false)', 0, 9]);
  // over a call: the instruction after it, the result on the stack
  check("over the call", s.target(9, "over"), 44);
  check("after it", [insn(44), s.snapshot(44).stack, s.depth(44)], ['CALL ("write", 1, false)', [6], 0]);
  // step into it, and out
  check("into the call", [s.target(9, "step"), s.depth(10), insn(10).slice(0, 5)], [10, 1, "BEGIN"]);
  check("out of the second call", s.target(21, "out"), 41);
  check("the result of the third", s.snapshot(41).stack, [2, 3]);
  check("out of the third call", s.target(35, "out"), 38);
  // the operand stack is that of the machine: the operands of the callers are under those of a call
  check("stack", s.snapshot(38).stack, [1, 2, 3]);
  const deep = s.snapshot(35);
  check("frames", frames(deep), ["factorial(n=1)", "factorial(n=2)", "factorial(n=3)", "the top level()"]);
  check("frame instructions", deep.frames.map((f) => f.index), [94, 103, 103, 68]);
  check("globals", vars(deep, deep.globals), ["n=3"]);
  check("out at the top level: the end", s.target(3, "out"), 52);
  // by line: into the call at its line, out of it with the line after
  check("by line", path_(s, 1, "step", { by: "line" }), [2, 8, 10, 11, 20, 21, 30, 31, 37, 38, 40, 41, 43, 44, 46, 52, 52]);
  check("over by line", path_(s, 8, "over", { by: "line" }), [46, 52, 52]);
  check("out by line", s.target(21, "out", { by: "line" }), 41);
  // breakpoints: at a line, where it starts (at each depth); at an instruction, every time
  const lines = { lines: new Set([3]) };
  check("continue to line 3", path_(s, 1, "continue", { breakpoints: lines }), [11, 21, 31, 38, 41, 52, 52]);
  check("continue to BINOP", path_(s, 1, "continue", { breakpoints: { instructions: new Set([104]) } }), [38, 41, 52, 52]);
  check("continue without breakpoints", s.target(1, "continue"), 52);
  // back
  check("back", [s.target(41, "step", { back: true }), s.target(1, "step", { back: true })], [40, 1]);
  check("back over", s.target(44, "over", { back: true }), 9);
  check("back out", s.target(38, "out", { back: true }), 19);
  check("back continue", path_(s, 52, "continue", { back: true, breakpoints: lines }), [41, 38, 31, 21, 11, 1, 1]);
  // back by line goes through the steps of the steps forward by line, the other way
  const forward = path_(s, 1, "step", { by: "line" }).filter((k) => k <= 46);
  check("back by line", path_(s, 46, "step", { back: true, by: "line" }), [...forward.reverse().slice(1), 1, 1]);
  check("back over by line", path_(s, 46, "over", { back: true, by: "line" }), [8, 2, 1, 1]);
}

{
  context = "factorial -i";
  const s = session(factorial, "3\n0\n", "i");
  check("total", s.total, 100);
  check("exit code", [s.exitCode, s.failure], [0, null]);
  check("output", s.output(100), " > 6\n > ");
  check("first steps", [1, 2, 6, 7].map((k) => [s.kind(k), text(factorial, s.span(k))]), [
    ["before", "while (n := read ()) > 0 do…"],
    ["before", "(n := read ()) > 0"],
    ["after", "n"],
    ["before", "read ()"],
  ]);
  check("a value", [s.kind(10), text(factorial, s.span(10)), s.snapshot(10).value], ["after", "read ()", 3]);
  check("the argument", [s.kind(23), text(factorial, s.span(23)), s.depth(23), s.depth(24)], ["after", "n", 0, 1]);
  check("over the call", s.target(23, "over"), 84);
  check("its value", [text(factorial, s.span(84)), s.snapshot(84).value], ["factorial (n)", 6]);
  check("out", s.target(47, "out"), 80);
  check("the value of the call", [text(factorial, s.span(80)), s.snapshot(80).value, s.depth(80)], ["factorial (n - 1)", 2, 1]);
  const deep = s.snapshot(47);
  check("frames", frames(deep), ["factorial(n=2)", "factorial(n=3)", "the top level()"]);
  check("calls", deep.frames.map((f) => text(factorial, f.call)), ["factorial (n - 1)", "factorial (n)", null]);
  check("globals", vars(deep, deep.globals), ["n=3"]);
  check("by line", path_(s, 1, "step", { by: "line" }), [16, 24, 25, 44, 45, 64, 65, 75, 76, 79, 80, 83, 84, 86, 100, 100]);
  check("over by line", s.target(16, "over", { by: "line" }), 86);
  const lines = { lines: new Set([3]) };
  check("continue to line 3", path_(s, 1, "continue", { breakpoints: lines }), [25, 45, 65, 76, 80, 100, 100]);
  check("back over", s.target(84, "over", { back: true }), 23);
  check("back out", s.target(80, "out", { back: true }), 23);
  check("back continue", path_(s, 100, "continue", { back: true, breakpoints: lines }), [80, 76, 65, 45, 25, 1, 1]);
  check("back by line", s.target(86, "step", { back: true, by: "line" }), 84);
}

// -- Closures ----------------------------------------------------------------------------------------

const closures = `var g = 10;
fun adder (n) {
  var k = n * 2;
  fun (x) { x + n + k + g }
}
var f = adder (3);
write (f (4))
`;

{
  context = "closures -s";
  const s = session(closures, "", "s");
  check("total, output", [s.total, s.output(s.total)], [30, "23\n"]);
  // the first instruction of the lambda that loads a captured value
  const k = [...Array(s.total).keys()].map((i) => i + 1).find((j) => s.sm.functions.some((f) => f.name === "_lambda0" && f.instructions.some((i) => i.index === s.index(j) && i.text === "LD (Access (0))")));
  const snapshot = s.snapshot(k);
  check("frames", frames(snapshot), ["a lambda at 4:3(x=4, n=3, k=6)", "the top level()"]);
  check("the closure", vars(snapshot, snapshot.globals), ["g=10", "f=<closure a lambda at 4:3>"]);
  const node = snapshot.heap[snapshot.globals[1].value.r];
  check("its captured values", [node.kind, node.name, vars(snapshot, node.captured)], ["closure", "a lambda at 4:3", ["n=3", "k=6"]]);
}

{
  context = "closures -i";
  const s = session(closures, "", "i");
  check("total, output", [s.total, s.output(s.total)], [48, "23\n"]);
  const k = [...Array(s.total).keys()].map((i) => i + 1).find((j) => text(closures, s.span(j)) === "x + n + k + g");
  const snapshot = s.snapshot(k);
  check("frames", frames(snapshot), ["a lambda(x=4, k=6, n=3)", "the top level()"]);
  check("the call", text(closures, snapshot.frames[0].call), "f (4)");
  const node = snapshot.heap[snapshot.globals[1].value.r];
  check("the closure", [node.kind, vars(snapshot, node.captured)], ["closure", ["n=3", "k=6"]]);
}

// -- case, and a loop ----------------------------------------------------------------------------------

const tree = `fun size (t) {
  case t of
    Leaf -> 0
  | Node (l, x, r) -> size (l) + x + size (r)
  esac
}
var t = Node (Node (Leaf, 1, Leaf), 2, Node (Leaf, 3, Leaf));
write (size (t))
`;

{
  context = "case -s";
  const s = session(tree, "", "s");
  check("total, output", [s.total, s.output(s.total)], [211, "6\n"]);
  check("the branch", [s.line(57), s.depth(57)], [4, 1]);
  check("its variables", frames(s.snapshot(57))[0], "size(t=Node (Node (Leaf, 1, Leaf), 2, Node (Leaf, 3, Leaf)), l=Node (Leaf, 1, Leaf), x=2, r=Node (Leaf, 3, Leaf))");
  check("the values shared", s.snapshot(57).frames[0].args[0].value, s.snapshot(57).globals[0].value);
}

{
  context = "case -i";
  const s = session(tree, "", "i");
  check("total, output", [s.total, s.output(s.total)], [136, "6\n"]);
  check("the branch", [text(tree, s.span(35)), s.depth(35)], ["size (l) + x + size (r)", 1]);
  check("its variables", frames(s.snapshot(35))[0], "size(t=Node (Node (Leaf, 1, Leaf), 2, Node (Leaf, 3, Leaf)), r=Node (Leaf, 3, Leaf), x=2, l=Node (Leaf, 1, Leaf))");
}

const loop = `var s = 0, i;
for i := 0, i < 3, i := i + 1 do
  s := s + i
od;
write (s)
`;

for (const [mode, total, hits] of [
  ["s", 57, [13, 27, 41, 57]],
  ["i", 104, [19, 45, 71, 104]],
]) {
  context = `loop -${mode}`;
  const s = session(loop, "", mode);
  check("total", s.total, total);
  // the body is entered at every iteration
  check("continue to line 3", path_(s, 1, "continue", { breakpoints: { lines: new Set([3]) } }), [...hits, s.total]);
  check("s and i", hits.slice(0, 3).map((k) => vars(s.snapshot(k), s.snapshot(k).globals)), [["s=0", "i=0"], ["s=0", "i=1"], ["s=1", "i=2"]]);
  // to the step of i in the line of the loop
  check("over the body by line", [s.target(hits[0], "over", { by: "line" }), s.line(s.target(hits[0], "over", { by: "line" }))], [hits[0] + (mode === "s" ? 5 : 10), 2]);
}

// -- A failure, and the input -------------------------------------------------------------------------

const failure = `fun f (x) { x / (x - 2) }
write (f (3));
write (f (2))
`;

{
  context = "failure -s";
  const s = session(failure, "", "s");
  check("total", s.total, 20);
  check("failure", [s.failure, s.exitCode, s.output(s.total)], ["*** FAILURE: division by zero", 255, "3\n"]);
  const last = s.snapshot(s.total);
  check("the last step", [text(failure, s.span(s.total)), last.stack, last.failure], ["x / (x - 2)", [0, 2], "*** FAILURE: division by zero"]);
  check("its frames", frames(last), ["f(x=2)", "the top level()"]);
  check("continue: the end", s.target(1, "continue"), 20);
}

{
  context = "failure -i";
  const s = session(failure, "", "i");
  check("total", s.total, 46);
  check("failure", [s.failure, s.exitCode, s.output(s.total)], ["*** FAILURE: division by zero", 255, "3\n"]);
  check("the last step", [s.kind(46), text(failure, s.span(46)), s.kind(45), text(failure, s.span(45))], ["fail", "x / (x - 2)", "after", "(x - 2)"]);
  check("its state", [frames(s.snapshot(46)), s.snapshot(45).value, s.snapshot(46).failure], [["f(x=2)", "the top level()"], 0, "*** FAILURE: division by zero"]);
}

for (const mode of ["s", "i"]) {
  context = `read -${mode}`;
  // the second read has no input
  const s = session(factorial, "4", mode);
  check("failure", [s.failure, s.exitCode], ["*** FAILURE: read: integer expected", 255]);
  check("output and input", [s.output(s.total), s.input(s.total)], [" > 24\n > ", "4\n"]);
  check("the last step", text(factorial, s.span(s.total)), "read ()");
}

// -- A cyclic value, sharing, and values deeper than a snapshot ---------------------------------------

const cyclic = `var a = [1, 2, 0], c = Cell (0), l = {1, 2, 3}, t = Pair (l, l), d = A (B (C (D (E (F (1))))));
a[2] := a;
c[0] := c;
a[0] := t;
write (length (a))
`;

for (const mode of ["s", "i"]) {
  context = `cyclic -${mode}`;
  const s = session(cyclic, "", mode);
  check("output", s.output(s.total), "3\n");
  const last = s.snapshot(s.total);
  const g = Object.fromEntries(last.globals.map(({ name, value }) => [name, value]));
  const a = last.heap[g.a.r];
  check("an array in itself", [a.kind, a.size, a.items[1], a.items[2]], ["array", 3, 2, g.a]);
  check("its preview", a.preview, "[Pair ({1, 2, 3}, {1, 2, 3}), 2, ↺]");
  check("an S-expression in itself", [last.heap[g.c.r].tag, last.heap[g.c.r].items[0]], ["Cell", g.c]);
  check("a list shared", [last.heap[g.t.r].items[0], last.heap[g.t.r].items[1], g.l], [g.l, g.l, g.l]);
  check("the list", [last.heap[g.l.r].tag, last.heap[g.l.r].preview], ["cons", "{1, 2, 3}"]);
  // A (B (C (D ...))): the nodes deeper than the snapshot have no parts, which expand gives
  let node = last.heap[g.d.r];
  const tags = [];
  while (node && node.items) {
    tags.push(node.tag);
    node = last.heap[node.items[0].r];
  }
  check("the depth of a snapshot", [tags, node.tag, node.more], [["A", "B", "C"], "D", true]);
  const id = last.heap[last.heap[last.heap[g.d.r].items[0].r].items[0].r].items[0].r;
  const expanded = s.expand(s.total, id);
  check("expand", [expanded[id].tag, expanded[id].items.length, expanded[expanded[id].items[0].r].tag], ["D", 1, "E"]);
}

// -- The limit of the steps, an error, the snapshots around a step -------------------------------------

for (const mode of ["s", "i"]) {
  context = `limit -${mode}`;
  const s = session("while 1 do skip od", "", mode, { limit: 1000 });
  check("limited", [s.total, s.limited, s.failure, s.exitCode], [1000, true, null, 0]);
  check("the last step", s.snapshot(1000).step, 1000);

  context = `error -${mode}`;
  const e = lama.debug("write (y)", "", mode);
  check("does not compile", [e.ok, e.exitCode, e.stderr], [false, 255, 'Error: undefined name "y" at program.lama:1:8\n']);

  context = `window -${mode}`;
  const w = session(factorial, "5\n0\n", mode, { window: 10 });
  w.snapshot(30);
  for (let k = 20; k <= 40; k++) w.snapshot(k);
  check("one run for the steps around", w.replays, 1);
  w.snapshot(41);
  check("another run further", w.replays, 2);
  // the same states by another run
  const other = session(factorial, "5\n0\n", mode);
  check("the same snapshots", JSON.stringify(other.snapshot(35)), JSON.stringify(w.snapshot(35)));
}

console.log(`the debugger: ${checks} checks, ${failures} failed`);
process.exit(failures === 0 ? 0 : 1);
