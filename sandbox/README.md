# The Lama sandbox

A web page that runs Lama programs in the browser, published with the specification at
<https://pltools.github.io/Lama/sandbox/>. It runs the interpreters of the compiler itself: the
driver, the frontend and both interpreters (`-i`, the interpreter of the source, and `-s`, the stack
machine) are compiled to JavaScript with [js_of_ocaml](https://ocsigen.org/js_of_ocaml/). A run is
`lamac -i program.lama < input` (or `-s`): the same checks, messages and exit codes as the native
compiler's. The page also shows the code of the stack machine that the compiler makes of the
program, each instruction linked to the expression it is compiled from, and has a debugger that
steps through a program with either interpreter.

## What runs

- The programs that the interpreters run: the language with the functions `read`, `write`,
  `length`, `string` and `compare` of the standard library, and no other; a function of `Std` that
  the interpreters lack (`printf`, `stringInt`, ...) is an undefined name, as in the native
  interpreters.
- A program imports the units of the standard library as with an installed native compiler: the
  sandbox has their interfaces (`stdlib/x64/*.i`, as the build makes them) next to that of the
  runtime (`Std.i`), so `import List;` finds the unit, and its infix operators (`+++`) are
  operators of the program. But the interpreters run a single unit and do not have the functions of
  another: a call of one (`size (l)`, `l +++ m`) is an undefined name, as in the native
  interpreters; a unit that is not in the standard library is the error `could not find an
  interface file for import`.
- Integers have 32 bits, those of js_of_ocaml, not 63 as in the interpreters of the native compiler
  on a 64-bit machine: arithmetic wraps around at 2<sup>31</sup>, and an integer constant or a line
  of the input out of that range is an error (`integer constant ... is out of range`, `read: integer
  ... is out of range`).
- The code is compiled in continuation-passing style (`--effects=cps`): the parser of the compiler
  (Ostap) is written in that style, and in plain JavaScript its depth of calls grows with the length
  of the program, beyond the stack of a browser after a few lines. So the depth of recursion of a
  program is limited by the memory only: where the native interpreter of the source fails with
  `*** FAILURE: stack overflow`, the sandbox runs until it is stopped.
- It is slower than the native interpreters, 5 to 20 times in Node.js (a browser takes up to three
  times as long for a short program); most of the time of a small program goes to parsing it.

A run is stopped after 20 seconds, or when its output is longer than 200,000 characters; the Stop
button stops it at once.

## The page

- `web/index.html`, `web/sandbox.css`, `web/src/*.js`: the page. The editor is
  [Monaco](https://microsoft.github.io/monaco-editor/), the editor of VS Code, bundled with
  [esbuild](https://esbuild.github.io/) (no CDN); `web/src/lama-language.js` has the highlighting of
  Lama (a Monarch tokenizer, written from the lexer of the compiler). `Ctrl+Enter` runs the
  program.
- `web/run-worker.js`: the Web Worker in which a program runs, so that the page can stop it by
  terminating the worker. Every run has a worker of its own, which the page starts (and which
  loads the compiler) while it waits for the run; so has a session of the debugger, which stays in
  its worker until the debugging ends.
- `web/lama.js`: `lama.run(source, input, mode)`, which runs `lamac.js` for one program and returns
  `{stdout, stderr, output, exitCode}`, `lama.sm(source)`, which compiles it into the code of the
  stack machine, and `lama.debug(source, input, mode)`, which runs it step by step (see the comment
  at its start, and the debugger below). It works in a Web Worker and in Node.js.
- `web/src/sm-view.js`: the tab "Stack machine code"; `web/src/debug-view.js`: the state panel of
  the debugger.

### The stack machine code

The tab "Stack machine code", next to the output, shows the code that `lamac -s` makes of the
program before it runs it (and `lamac -dsl` writes into a file): the instructions of each function,
from its label and `BEGIN` to its `END`, the declarations of the names (`IMPORT`, `PUBLIC`,
`EXTERN`) folded. Each instruction has the span of the innermost expression of the program which
it is compiled from:

- the instruction under the mouse, or selected (by a click, or with the arrow keys in the list),
  marks its expression in the editor;
- the cursor in the editor marks the instructions of the innermost expression around it: those
  compiled from the expression itself, and, lighter, those of the expressions in it;
- an instruction without a span (a declaration, or the prologue of the top-level code) marks
  nothing.

The code is compiled when the tab is shown, and again 0.6 s after the last change of the program
while it is shown; until then the code of the program before is dimmed and linked to nothing. A
compilation takes a second or two (it is the parse, as for a run), so the page does not compile
while the tab is hidden. If the program does not compile, the tab shows the error, as the output
does. Every compilation is in a Web Worker of its own, as a run, and a newer one stops an older one.

### Debugging

Debug (`F5`) runs the program in the debugger (see below) with the interpreter chosen and the input,
in a Web Worker of its own that keeps the session, and shows its first step. A bar of commands, as
in VS Code, appears under the controls, and the state of the program at the step in a panel on the
right:

- restart (the first step), back (`F8`), step (`F11`), step over (`F10`), step out (`Shift+F11`),
  continue to a breakpoint (`F5`); stepping by instruction (`-s`) or expression (`-i`), or by line;
  the number of the step, and a slider over all of them; stop (`Shift+F5`);
- breakpoints: a click in the margin of the editor sets or clears one at a line (or `F9` at the
  line of the cursor), a click in the gutter of the stack machine code at an instruction;
- in the program, the expression of the step and its line are marked (an expression evaluated, in
  green, with its value after it); with `-s` the stack machine code is shown, and the instruction of
  the step is marked in it;
- the state: the operand stack (`-s`) or the value of the expression (`-i`), the call stack (a click
  on a frame shows its variables, and marks its call in the program and in the code), the
  variables of the frame, the globals, the input read and the output written so far (which the
  output tab shows too). Arrays, S-expressions and closures expand, a value shared has its number,
  and a value in itself is shown as such.

Editing the program, its input or the interpreter, or Run, ends the debugging. The About text of the
page says how long the debugger takes.
- `examples/`: the examples of the page.

### Links to programs

The page takes a program from the fragment of its URL, so that a link can open it with a program:

    sandbox/#code=<program>[&input=<input>][&mode=s]

`<program>` and `<input>` are [base64url](https://www.rfc-editor.org/rfc/rfc4648#section-5) (`-`
and `_` instead of `+` and `/`) of the UTF-8 bytes of the text, with or without the `=` padding;
`mode=s` selects the stack machine, the interpreter of the source is the default. For example,
`sandbox/#code=d3JpdGUgKDQyKQ` opens `write (42)`. The Share button makes such a link to the
program in the editor; without a fragment, the page opens the program edited last (kept in the
browser) or the first example. In Perl, which builds the HTML specification, a program is
`MIME::Base64::encode_base64url($program)` of its UTF-8 bytes; in JavaScript, see
`web/src/fragment.js`.

## The compiler in JavaScript

- `dune`: `lamac.js` is `src/Driver.ml` as it is (copied), linked with the frontend and the
  interpreters (`liba`). It is built only in the release profile (whole-program compilation) and
  where js_of_ocaml is installed, so a plain `dune build` or `dune test` does not need js_of_ocaml.
  It is tested with js_of_ocaml 6.5; versions before 6.3 miscompile a `try ... with` around a
  comparison, which Ostap uses.
- `host/`: the implementation of `src/host` (what the compiler asks of the system: the name of the
  operating system, the current directory, the identifier of the process, the file of the
  executable) for JavaScript. The native compiler asks the system through `posix-uname` and `Unix`,
  whose C code JavaScript does not have.
- Strings: an OCaml string is an object of its own in `lamac.js` (`--disable=use-js-string`), not a
  JavaScript string. The compiler attaches the position of a name to the string of each of its
  occurrences, in tables with physical equality (`Language.Loc`), and JavaScript strings with the
  same contents are physically equal: an error about a name would be reported at another of its
  occurrences.
- `Sandbox_sm.ml`: a run with the task `sm` (`lama.sm`) compiles the program as `lamac -s` does and
  gives its code, grouped by function, with the spans of the instructions (`SM.compile_spans`, as
  `lamac -dsl` dumps them), instead of running the driver; its warnings and its error are those of
  the driver.
- `Sandbox_debug.ml`: a run with the task `debug` (`lama.debug`) compiles the program as the driver
  does, runs it with the step hook of the interpreter (see the debugger below), and gives a session
  that stays after the run: the compiled program and the record of its steps, from which it shows
  the state at any step.
- `Sandbox_process.ml`: the command line, the files, the standard input and outputs of a run, which
  `lama.js` gives to `lamac.js`; `lamac.js` is a function of the global object (`--wrap-with-fun`),
  and every run calls it with a global object of its own, so that every run starts afresh, as a
  process. The interfaces of the runtime (`runtime/Std.i`) and of the units of the standard library
  (`stdlib/x64/*.i`, which the build of the standard library makes with the native compiler) are in
  the file system of js_of_ocaml (`--file`), in the directory where the driver looks for them, as
  an installed compiler has them; they add about 2 KB to `lamac.js`.

## The debugger

`lama.debug(source, input, mode)` runs a program step by step with one of the interpreters of the
compiler, the same code as `lamac -i` and `lamac -s`: there is no interpreter of its own. Each
interpreter takes an optional hook that it calls at every step (`SM.run ~step` before every
instruction, with its number and the configuration of the machine; `Language.eval ~step` before and
after every expression of the source with a span, with its value, and at the calls and the returns of
the functions); the native driver gives no hook.

A browser can not pause a program in a Web Worker and resume it (that would need
`SharedArrayBuffer`, which needs headers that GitHub Pages does not send), so the debugger replays:

- **The first run.** `lama.debug` parses and compiles the program once, and runs it to its end, or
  to 1,000,000 steps (`lama.DEBUG_LIMIT`; a longer program can be debugged up to there, and the
  session says that it is `limited`). It records, for every step, its position (the instruction, or the span of the
  expression) and the depth of the calls, and where the output and the input stand; the slider has
  all the steps, and the last one has the failure, if the program fails.
- **A step shown** is a run of the program from its start, with the same input, up to that step,
  which the hook stops by an exception. The run makes the snapshots of the steps around the one
  asked for (50 on each side, up to 500 for a program of 500,000 steps or more) and keeps them, so that a step forward or back, and the steps of the
  commands near it, show without another run. Each run checks that its steps are those of the first
  run.
- **The commands** go to a step that the record of the first run gives at once, without running the
  program: step (the next step; by line, the next step on another line at the same depth or lower,
  or the first step of a function called), step over (the next step at the same depth or lower; by
  line, on another line), step out (the next step at a lower depth), continue (the next step at a
  breakpoint: at a line, a step on that line after a step on another line or at another depth; at an
  instruction, every step of it). Back mirrors them: the step before that meets the same condition;
  by line, the first step of that line, so that a step back by line returns where a step by line
  came from. The slider goes to any step.
- **A snapshot** has the state at its step: the operand stack (`-s`) or the value of the expression
  (`-i`), the frames of the calls with their arguments, locals and captured variables (from the
  debug information of the code for `-s`: the names of the scopes in `BEGIN`), the global
  variables, the output written and the input read so far. Arrays, S-expressions, strings and
  closures are nodes with numbers, so that a value shared or in a cycle is one node, given once;
  a snapshot gives the values to a depth of 3 and 400 nodes with their parts, and `expand` gives the
  parts of a deeper one (which may run the program again to its step).

How long it takes, for a loop of about 1,000, 100,000 and 1,000,000 steps, measured in the page
(Chromium and Firefox; a shared machine with a load of about 20, so the times vary by a factor of
two), from the click to the step shown:

| steps | Debug (the worker, the parse and the first run) | a step far away (slider) | a step next to one shown |
|---|---|---|---|
| 1,000 | 1.4-1.6 s | 0.03-0.07 s | 0.01-0.04 s |
| 100,000 | 1.7-2.3 s | 0.26-0.43 s | 0.01-0.06 s |
| 1,000,000 | 2.8-5.1 s | 1.2-3.3 s | 0.01-0.22 s |

`-i` takes about twice as long as `-s` for the same number of steps. The commands that go far
(over, out, continue) are computed from the record of the first run in milliseconds; what takes
time is the run to the step. The page says so in its About text.

## Building and testing

The compiler in JavaScript needs js_of_ocaml (`opam install js_of_ocaml-compiler js_of_ocaml`,
6.5 or later) and what the native build of the standard library needs (its interfaces are made
by compiling it), the page Node.js 18 or later with npm:

    make -C sandbox            # the page in sandbox/_site/
    make -C sandbox serve      # serves it on http://localhost:8000/
    make -C sandbox test       # compares the sandbox with the native interpreters

The compiler in JavaScript parses, as the native one does, with the ostap that `Lama.opam` pins
(`pin-depends`), which `opam install . --deps-only` installs; with ostap 0.6.1 the sandbox parses 3
to 6 times slower.

Open the page through an HTTP server (`make serve`): Chromium and the browsers built on it load
neither its script nor its Web Worker from a `file://` URL; Firefox does.
`make test` (`dune build --profile=release @sandbox/runtest`) runs the regression tests, the
examples, the programs of `test/cases/` and programs that import the units of the standard library
(each alone, and all at once) with `lamac.js` and with `src/Driver.exe` (given the interfaces of the
standard library with `-I`), in both interpreters, and compares their standard output, standard
error and exit code (`test/compare.js`; it lists the programs that differ in the sandbox, and why).
It also compiles each program with `lama.sm`, and checks that the code, with the spans, is the dump
of `src/Driver.exe -s -dsl`, with the same warnings, or that both give the same error; and runs each
program in the debugger, in both interpreters, and checks that its last step has the output of the
native run, with its failure and exit code, and that a run again to the last step has the same
steps. `test/debug.js` tests the debugger on sample programs: the numbers of the steps, the states
at chosen steps, and the steps that the commands go to (recursion, closures, `case`, a loop, a
failure, `read` with input, a cyclic value, values deeper than a snapshot, the limit of the steps).

The workflow of the specification (`.github/workflows/spec.yml`) builds and tests the sandbox and
publishes it in `sandbox/` next to the HTML specification, whose page links to it. To build the
whole site locally:

    make -C spec site && make -C sandbox SITE=../spec/_html/sandbox
