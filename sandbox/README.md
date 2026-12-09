# The Lama sandbox

A web page that runs Lama programs in the browser, published with the specification at
<https://pltools.github.io/Lama/sandbox/>. It runs the interpreters of the compiler itself: the
driver, the frontend and both interpreters (`-i`, the interpreter of the source, and `-s`, the stack
machine) are compiled to JavaScript with [js_of_ocaml](https://ocsigen.org/js_of_ocaml/). A run is
`lamac -i program.lama < input` (or `-s`): the same checks, messages and exit codes as the native
compiler's. The page also shows the code of the stack machine that the compiler makes of the
program, each instruction linked to the expression it is compiled from.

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
  loads the compiler) while it waits for the run.
- `web/lama.js`: `lama.run(source, input, mode)`, which runs `lamac.js` for one program and returns
  `{stdout, stderr, output, exitCode}`, and `lama.sm(source)`, which compiles it into the code of
  the stack machine (see the comment at its start). It works in a Web Worker and in Node.js.
- `web/src/sm-view.js`: the tab "Stack machine code".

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
- `Sandbox_process.ml`: the command line, the files, the standard input and outputs of a run, which
  `lama.js` gives to `lamac.js`; `lamac.js` is a function of the global object (`--wrap-with-fun`),
  and every run calls it with a global object of its own, so that every run starts afresh, as a
  process. The interfaces of the runtime (`runtime/Std.i`) and of the units of the standard library
  (`stdlib/x64/*.i`, which the build of the standard library makes with the native compiler) are in
  the file system of js_of_ocaml (`--file`), in the directory where the driver looks for them, as
  an installed compiler has them; they add about 2 KB to `lamac.js`.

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
of `src/Driver.exe -s -dsl`, with the same warnings, or that both give the same error.

The workflow of the specification (`.github/workflows/spec.yml`) builds and tests the sandbox and
publishes it in `sandbox/` next to the HTML specification, whose page links to it. To build the
whole site locally:

    make -C spec site && make -C sandbox SITE=../spec/_html/sandbox
