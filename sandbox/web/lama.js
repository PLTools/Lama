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

     lama.sm(source) -> {stdout, stderr, output, exitCode, sm}

   compiles the program into the code of the stack machine, as "lamac -s program.lama" does before
   it runs the program, and does not run it (see ../Sandbox_sm.ml). sm is the code, null if the
   program does not compile (the error is on stderr, as that of the driver):
   {declarations, functions: [{name, source, instructions}]}, an instruction being {index, text,
   span}: its number in the code, its text as "lamac -ds" writes it, and the span of the expression
   it is compiled from, [line, column, line, column] (the end just after the last token), or null.

     lama.debug(source, input, mode[, options]) -> a session, or {ok: false, stdout, stderr, exitCode}

   runs the program step by step (see ../Sandbox_debug.ml): it compiles it as lama.run does, and runs
   it to its end, or to options.limit steps (DEBUG_LIMIT by default); then the session shows the
   state at any of its steps, which it gets by running the program again from its start, with the
   same input (see Session below). If the program does not compile, the result is that of the
   compiler, as for lama.run.

     lama.exec(args, files, input[, options]) -> the same as run

   runs "lamac args" with the files (an object of names and contents) created first; options.task
   is the task of the run for lamac.js ("sm" for lama.sm, "debug" for lama.debug, with
   options.limit), and the result has the code sm, or the session, it gives.

   Every run is a run of lamac.js from its start, as a process of its own: nothing is left of the
   runs before it (a session of the debugger keeps its run). In a Web Worker,
   importScripts("lamac.js", "lama.js") defines "lama"; in Node.js,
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
      task: options.task,
      limit: options.limit,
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
    const result = { stdout: text(1), stderr: text(2), output, exitCode: exitCode === null ? 0 : exitCode };
    if (options.task === "sm") result.sm = run.sm || null;
    if (options.task === "debug") result.session = run.session || null;
    return result;
  }

  function run(source, input, mode, options) {
    if (mode !== "i" && mode !== "s") throw new Error(`lama.run: mode "i" or "s" expected, not "${mode}"`);
    return exec(["-" + mode, PROGRAM], { [PROGRAM]: source }, input, options);
  }

  function sm(source) {
    return exec(["-s", PROGRAM], { [PROGRAM]: source }, "", { task: "sm" });
  }

  // The debugger

  // the number of steps after which the first run of a program stops
  const DEBUG_LIMIT = 1000000;
  // the snapshots made around a step shown, on each side: from 50, for a program of 50,000 steps or
  // less, to 500, for 500,000 steps or more (a snapshot takes up to a millisecond, a run to a step
  // of a long program seconds)
  const debugWindow = (total) => Math.min(500, Math.max(50, Math.round(total / 1000)));
  // the snapshots kept
  const DEBUG_CACHE = 3000;

  const bytes = (s) => Uint8Array.from(s, (c) => c.charCodeAt(0));
  const utf8 = (b) => new TextDecoder().decode(b);

  // the last pair (step, n) of marks (an Int32Array of pairs, in the order of the steps) whose step
  // is at most k, its n; 0 before the first
  function marked(marks, k) {
    let lo = 0;
    let hi = marks.length / 2 - 1;
    let found = 0;
    while (lo <= hi) {
      const mid = (lo + hi) >> 1;
      if (marks[2 * mid] <= k) {
        found = marks[2 * mid + 1];
        lo = mid + 1;
      } else hi = mid - 1;
    }
    return found;
  }

  /* A program run step by step: its steps are numbered from 1 to total. A step is an instruction of
     the stack machine (-s), or an expression of the source (-i) before it is evaluated or after it
     is ("after", with its value), and, after a failure, the expression that fails ("fail"); the
     state of a step is the state before its instruction, or at its expression.

     - total, limited (the program ran longer than the limit: the steps are its first ones), failure
       (the message of the failure or of the error that ends it, or null), exitCode, stderr (the
       warnings of the compiler), mode, sm (-s: the code, as lama.sm gives it);
     - depth(k), line(k), span(k), kind(k) ("instruction", "before", "after", "fail"), index(k) (-s:
       the number of the instruction);
     - output(k), input(k): the output written before the step, and the input read before it (the
       last step has all of them), as text;
     - snapshot(k): the state at the step (see ../Sandbox_debug.ml), with its output and input;
       expand(k, id): the parts of the value id of snapshot(k) that it does not give;
     - target(k, command, options): the step that a command of the debugger goes to from the step k
       (see there). */
  class Session {
    constructor(raw, result, options) {
      this.raw = raw;
      this.ok = true;
      this.mode = raw.mode;
      this.total = raw.total;
      this.limited = raw.limited;
      this.limit = options.limit || DEBUG_LIMIT;
      this.failure = raw.failure;
      this.exitCode = raw.exitCode;
      this.stderr = result.stderr;
      this.window = options.window === undefined ? debugWindow(raw.total) : options.window;
      this.positions = raw.positions;
      this.depths = raw.depths;
      this.outputMarks = raw.outputMarks;
      this.inputMarks = raw.inputMarks;
      this.outputBytes = bytes(raw.output);
      this.inputBytes = bytes(raw.input);
      this.cache = new Map();
      this.replays = 0;
      if (this.mode === "s") {
        this.sm = raw.sm;
        this.spans = [];
        const all = [...raw.sm.declarations, ...raw.sm.functions.flatMap((f) => f.instructions)];
        for (const i of all) this.spans[i.index] = i.span;
      } else this.spans = raw.spans;
    }

    depth(k) {
      return this.depths[k - 1];
    }

    index(k) {
      return this.mode === "s" ? this.positions[k - 1] : undefined;
    }

    kind(k) {
      if (this.mode === "s") return "instruction";
      return ["before", "after", "fail", "fail"][this.positions[k - 1] & 3];
    }

    span(k) {
      const p = this.positions[k - 1];
      if (p < 0) return null;
      return (this.mode === "s" ? this.spans[p] : this.spans[p >> 2]) || null;
    }

    // the line of the step, 0 if it has no span
    line(k) {
      const span = this.span(k);
      return span ? span[0] : 0;
    }

    output(k) {
      const n = k >= this.total ? this.outputBytes.length : marked(this.outputMarks, k - 1);
      return utf8(this.outputBytes.subarray(0, n));
    }

    input(k) {
      const n = k >= this.total ? marked(this.inputMarks, this.total) : marked(this.inputMarks, k - 1);
      return utf8(this.inputBytes.subarray(0, n));
    }

    // The state at the step k: made by a run from the start up to the step and window steps after
    // it, which makes the snapshots of the steps around it too
    snapshot(k) {
      if (!this.cache.has(k)) {
        const lo = Math.max(1, k - this.window);
        const hi = Math.min(this.total, k + this.window);
        this.replays++;
        for (const s of this.raw.replay(lo - 1, hi - 1, hi - 1)) {
          s.step += 1;
          s.output = this.output(s.step);
          s.input = this.input(s.step);
          if (s.step === this.total && this.failure) s.failure = this.failure;
          this.cache.delete(s.step);
          this.cache.set(s.step, s);
        }
        while (this.cache.size > DEBUG_CACHE) this.cache.delete(this.cache.keys().next().value);
      }
      return this.cache.get(k);
    }

    expand(k, id) {
      this.replays++;
      return this.raw.expand(k - 1, id);
    }

    // Whether the step k stops "continue" at a breakpoint: at an instruction of the code
    // (breakpoints.instructions, -s), or at a line (breakpoints.lines) when it starts the line: the
    // step before it with a line is on another line, or at another depth (a call)
    hits(k, breakpoints) {
      const { lines, instructions } = breakpoints;
      if (instructions && this.mode === "s" && instructions.has(this.index(k))) return true;
      const line = this.line(k);
      if (!lines || line === 0 || !lines.has(line)) return false;
      for (let j = k - 1; j >= 1; j--) {
        const l = this.line(j);
        if (l !== 0) return l !== line || this.depth(j) !== this.depth(k);
      }
      return true;
    }

    // The first step of the line of the step k at its depth, going back from it (by line, back): the
    // steps deeper than it are part of the line if deeper (stepping over)
    lineStart(k, deeper) {
      const line = this.line(k);
      const depth = this.depth(k);
      let start = k;
      for (let j = k - 1; j >= 1; j--) {
        const d = this.depth(j);
        if (d < depth || (d > depth && !deeper)) break;
        if (d > depth) continue;
        const l = this.line(j);
        if (l === 0) continue;
        if (l !== line) break;
        start = j;
      }
      return start;
    }

    /* The step that a command goes to from the step k:
       - "step": the next step (by instruction or expression), or, by line, the next step on another
         line at the same depth or lower, or in a function called (entered);
       - "over": the next step at the same depth or lower (a call is stepped over); by line, the
         next one on another line at the same depth or lower;
       - "out": the next step at a lower depth (after the return of the function);
       - "continue": the next step at a breakpoint (see hits).
       options: {back, by: "step" or "line", breakpoints: {lines, instructions} (Sets)}. Back, the
       command goes to the step before that meets the same condition; by line, to the first step of
       that line (see lineStart). The end, or the start, if no step meets it. */
    target(k, command, { back = false, by = "step", breakpoints = {} } = {}) {
      const dir = back ? -1 : 1;
      const end = back ? 1 : this.total;
      const byLine = by === "line";
      if (command === "step" && !byLine) return Math.min(this.total, Math.max(1, k + dir));
      const depth = this.depth(k);
      const line = this.line(k);
      const tests = {
        step: (j) => this.line(j) !== 0 && ((this.line(j) !== line && this.depth(j) <= depth) || this.depth(j) > depth),
        over: byLine ? (j) => this.line(j) !== 0 && this.line(j) !== line && this.depth(j) <= depth : (j) => this.depth(j) <= depth,
        out: byLine ? (j) => this.line(j) !== 0 && this.depth(j) < depth : (j) => this.depth(j) < depth,
        continue: (j) => this.hits(j, breakpoints),
      };
      const test = tests[command];
      if (!test) throw new Error(`lama.debug: unknown command "${command}"`);
      for (let j = k + dir; j >= 1 && j <= this.total; j += dir) {
        if (!test(j)) continue;
        return back && byLine && (command === "step" || command === "over") ? this.lineStart(j, command === "over") : j;
      }
      return end;
    }
  }

  function debug(source, input, mode, options = {}) {
    if (mode !== "i" && mode !== "s") throw new Error(`lama.debug: mode "i" or "s" expected, not "${mode}"`);
    const result = exec(["-" + mode, PROGRAM], { [PROGRAM]: source }, input, {
      task: "debug",
      limit: options.limit || DEBUG_LIMIT,
    });
    if (!result.session) return { ok: false, stdout: result.stdout, stderr: result.stderr, exitCode: result.exitCode };
    return new Session(result.session, result, options);
  }

  return { run, sm, debug, exec, PROGRAM, DEBUG_LIMIT };
});
