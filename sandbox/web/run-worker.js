/* The Web Worker that runs a program of the page with lama.run (lama.js). The page starts a new
   one for every run, and stops a run by terminating its worker.

   Messages to the worker: {source, input, mode}. From the worker: {type: "ready"} once it has
   loaded the compiler; {type: "output", chunks: [{fd, text}]} while a program runs, at most every
   50 ms; {type: "done", exitCode, time} at its end (time: milliseconds). */

importScripts("lamac.js", "lama.js");

self.onmessage = (event) => {
  const { source, input, mode } = event.data;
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
