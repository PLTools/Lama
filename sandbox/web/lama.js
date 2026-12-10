/* Runs Lama programs with the compiler compiled to JavaScript (lamac.js, see ../dune), as
   "lamac -i program.lama < input" (or -s) runs them: with the same checks, messages and exit codes.

     lama.run(source, input, mode[, options]) -> {stdout, stderr, output, exitCode}

   source: the program; input: its standard input, the lines that "read" reads; mode: "i" (the
   interpreter of the source) or "s" (the stack machine). stdout and stderr are what the run wrote
   to each; output is the same as [{fd, text}] in the order of the program (fd 1 or 2); exitCode is
   that of the driver: 0, 255 after an error in the program ("Error: ...") or a failure at run time
   ("*** FAILURE: ..."), 2 after an internal error of the compiler ("Internal compiler error: ...", or
   "Fatal error: ..." for an exception that escapes the driver). If options
   has onOutput, onOutput(fd, text) is called for every piece of the output as it is written.

     lama.exec(args, files, input[, options]) -> the same

   runs "lamac args" with the files (an object of names and contents) created first.

   Every run is a run of lamac.js from its start, as a process of its own: nothing is left of the
   runs before it. In a Web Worker, importScripts("lamac.js", "lama.js") defines "lama"; in Node.js,
   require("./lama.js")(require("./lamac.js")) returns it. */

(function (root, make) {
  if (typeof module === "object" && module.exports) module.exports = make;
  else root.lama = make(root.lamac);
})(this, function (lamac) {
  "use strict";

  const PROGRAM = "program.lama";

  function exec(args, files, input, options = {}) {
    const decoders = { 1: new TextDecoder(), 2: new TextDecoder() };
    const output = [];
    let exitCode = null;
    const emit = (fd, text) => {
      if (text === "") return;
      output.push({ fd, text });
      if (options.onOutput) options.onOutput(fd, text);
    };
    // the run, as Sandbox_process.ml takes it. A process writes nothing after its exit: the exit of
    // js_of_ocaml can not stop the run there, and raises an exception which the driver may catch and
    // report (as an internal error) before it ends the run; the output before the exit is flushed
    // before quit is called
    const run = {
      argv: ["lamac", ...args],
      files,
      stdin: input,
      write(fd, bytes) {
        if (exitCode !== null) return;
        const data = Uint8Array.from(bytes, (c) => c.charCodeAt(0));
        emit(fd, decoders[fd].decode(data, { stream: true }));
      },
    };
    // The global object of the run: that of the page (or of Node.js), with the run and the exit,
    // and without what js_of_ocaml would take for Node.js ("process") or would keep a handler of the
    // run in ("addEventListener", for the uncaught exceptions, which are reported here)
    const global = Object.create(globalThis, {
      lamaProcess: { value: run },
      quit: {
        value: (code) => {
          if (exitCode === null) exitCode = code;
        },
      },
      process: { value: undefined },
      addEventListener: { value: undefined },
    });
    try {
      lamac(global);
    } catch (e) {
      // After quit, the exit of js_of_ocaml raises an exception, which ends the run
      if (exitCode === null) {
        if (Array.isArray(e) && run.fatal) run.fatal(e);
        else emit(2, "Fatal error: " + String(e) + "\n");
        exitCode = 2;
      }
    }
    for (const fd of [1, 2]) emit(fd, decoders[fd].decode());
    const text = (fd) => output.filter((o) => o.fd === fd).map((o) => o.text).join("");
    return { stdout: text(1), stderr: text(2), output, exitCode: exitCode === null ? 0 : exitCode };
  }

  function run(source, input, mode, options) {
    if (mode !== "i" && mode !== "s") throw new Error(`lama.run: mode "i" or "s" expected, not "${mode}"`);
    return exec(["-" + mode, PROGRAM], { [PROGRAM]: source }, input, options);
  }

  return { run, exec, PROGRAM };
});
