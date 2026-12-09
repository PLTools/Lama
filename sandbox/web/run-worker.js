/* The Web Worker that runs a program of the page with lama.run (lama.js), compiles it into the
   stack machine code with lama.sm, or runs it in the debugger with lama.debug. The page starts a new
   one for every run, every compilation and every session of the debugger, and stops one by
   terminating its worker.

   Messages to the worker: {source, input, mode} to run a program, {task: "sm", source} to compile
   it. From the worker: {type: "ready"} once it has loaded the compiler; {type: "output", chunks:
   [{fd, text}]} while a program runs, at most every 50 ms; {type: "done", exitCode, time} at its
   end (time: milliseconds); {type: "sm", sm, stderr, exitCode, time} after a compilation (sm: the
   code, or null if the program does not compile).

   The debugger (see Session in lama.js; the steps are numbered from 1):
   - {task: "debug", source, input, mode}: starts the session, which runs the program to its end
     (or to the limit of the steps); the answer is {type: "debug", ok, time, stderr, exitCode} and,
     if the program compiles, total, limited, limit, failure, mode, sm, then the state of the step 1;
   - {task: "goto", step}: the state of the step;
   - {task: "command", command, back, by, breakpoints: {lines, instructions}}: the state of the step
     that the command goes to from the step shown last (see Session.target);
   - {task: "expand", step, id}: {type: "expanded", step, id, nodes};
   the state of a step is {type: "state", step, snapshot, span, kind, index, depth, line, time}. */

importScripts("lamac.js", "lama.js");

let session = null;
let shown = 1;

function state(step) {
  const start = performance.now();
  const snapshot = session.snapshot(step);
  shown = step;
  postMessage({
    type: "state",
    step,
    snapshot,
    span: session.span(step),
    kind: session.kind(step),
    index: session.index(step),
    depth: session.depth(step),
    line: session.line(step),
    time: performance.now() - start,
  });
}

function debug({ task, source, input, mode, step, command, back, by, breakpoints, id }) {
  if (task === "debug") {
    const start = performance.now();
    const s = lama.debug(source, input, mode);
    const time = performance.now() - start;
    if (!s.ok) {
      postMessage({ type: "debug", ok: false, time, stderr: s.stderr, exitCode: s.exitCode });
      return;
    }
    session = s;
    postMessage({
      type: "debug",
      ok: true,
      time,
      stderr: s.stderr,
      exitCode: s.exitCode,
      total: s.total,
      limited: s.limited,
      limit: s.limit,
      failure: s.failure,
      mode: s.mode,
      sm: s.sm || null,
    });
    state(1);
  } else if (task === "goto") state(Math.min(session.total, Math.max(1, step)));
  else if (task === "command") {
    const sets = { lines: new Set(breakpoints.lines), instructions: new Set(breakpoints.instructions) };
    state(session.target(shown, command, { back, by, breakpoints: sets }));
  } else if (task === "expand") postMessage({ type: "expanded", step, id, nodes: session.expand(step, id) });
}

self.onmessage = (event) => {
  const { task, source, input, mode } = event.data;
  if (task === "sm") {
    const start = performance.now();
    const { sm, stderr, exitCode } = lama.sm(source);
    postMessage({ type: "sm", sm, stderr, exitCode, time: performance.now() - start });
    return;
  }
  if (task) {
    debug(event.data);
    return;
  }
  let chunks = [];
  let sent = performance.now();
  const send = () => {
    if (chunks.length > 0) postMessage({ type: "output", chunks });
    chunks = [];
    sent = performance.now();
  };
  const start = performance.now();
  const result = lama.run(source, input, mode, {
    onOutput(fd, text) {
      chunks.push({ fd, text });
      if (performance.now() - sent > 50) send();
    },
  });
  send();
  postMessage({ type: "done", exitCode: result.exitCode, time: performance.now() - start });
};

postMessage({ type: "ready" });
