/* The Web Worker that runs a program of the page with lama.run (lama.js), or compiles it into the
   stack machine code with lama.sm. The page starts a new one for every run and every compilation,
   and stops one by terminating its worker.

   Messages to the worker: {source, input, mode} to run a program, {task: "sm", source} to compile
   it. From the worker: {type: "ready"} once it has loaded the compiler; {type: "output", chunks:
   [{fd, text}]} while a program runs, at most every 50 ms; {type: "done", exitCode, time} at its
   end (time: milliseconds); {type: "sm", sm, stderr, exitCode, time} after a compilation (sm: the
   code, or null if the program does not compile). */

importScripts("lamac.js", "lama.js");

self.onmessage = (event) => {
  const { task, source, input, mode } = event.data;
  if (task === "sm") {
    const start = performance.now();
    const { sm, stderr, exitCode } = lama.sm(source);
    postMessage({ type: "sm", sm, stderr, exitCode, time: performance.now() - start });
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
