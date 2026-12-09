# The Lama sandbox

The interpreters of the compiler in JavaScript, for a web page that runs Lama programs in the
browser. The driver, the frontend and both interpreters (`-i`, the interpreter of the source, and
`-s`, the stack machine) are compiled to JavaScript with
[js_of_ocaml](https://ocsigen.org/js_of_ocaml/). A run is `lamac -i program.lama < input` (or
`-s`): the same checks, messages and exit codes as the native compiler's.

## What runs

- The programs that the interpreters run: the language with the functions `read`, `write`,
  `length`, `string` and `compare` of the standard library, and no other. A program can import no
  unit: the sandbox has the interface of the runtime (`Std.i`) and no standard library, so
  `import List;` is the error `could not find an interface file for import "List"`, and a function
  of `Std` that the interpreters lack (`printf`, `stringInt`, ...) is an undefined name, as in the
  native interpreters.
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

## The compiler in JavaScript

- `dune`: `lamac.js` is `src/Driver.ml` as it is (copied), linked with the frontend and the
  interpreters (`liba`). It is built only in the release profile (whole-program compilation) and
  where js_of_ocaml is installed, so a plain `dune build` or `dune test` does not need js_of_ocaml.
  It is tested with js_of_ocaml 6.5; versions before 6.3 miscompile a `try ... with` around a
  comparison, which Ostap uses.
- `host/`: the implementation of `src/host` (what the compiler asks of the system: the name of the
  operating system, the current directory, the identifier of the process, the file of the
  executable) for JavaScript. The
  native compiler asks the system through `posix-uname` and `Unix`, whose C code JavaScript does not
  have.
- `Sandbox_process.ml`: the command line, the files, the standard input and outputs of a run, which
  `web/lama.js` gives to `lamac.js`; `lamac.js` is a function of the global object
  (`--wrap-with-fun`), and every run calls it with a global object of its own, so that every run
  starts afresh, as a process. The interface of the runtime, `runtime/Std.i`, is in the file system
  of js_of_ocaml (`--file`).
- `web/lama.js`: `lama.run(source, input, mode)`, which runs `lamac.js` for one program and returns
  `{stdout, stderr, output, exitCode}` (see the comment at its start). It works in a Web Worker and
  in Node.js.

## Building and testing

The compiler in JavaScript needs js_of_ocaml (`opam install js_of_ocaml-compiler js_of_ocaml`,
6.5 or later), the test Node.js 18 or later:

    dune build --profile=release sandbox/lamac.js
    dune build --profile=release @sandbox/runtest

The compiler in JavaScript parses, as the native one does, with the ostap that `Lama.opam` pins
(`pin-depends`), which `opam install . --deps-only` installs; with ostap 0.6.1 the sandbox parses 3
to 6 times slower.

The test runs the regression tests and the programs of `test/cases/` with `lamac.js` and with
`src/Driver.exe`, in both interpreters, and compares their standard output, standard error and
exit code (`test/compare.js`; it lists the programs that differ in the sandbox, and why).
