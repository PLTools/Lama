// The page of the sandbox: the editor (Monaco), the controls, the runs in a Web Worker
// (run-worker.js), the stack machine code of the program (sm-view.js), and the debugger
// (debug-view.js). See ../../README.md.

import * as monaco from "monaco-editor/editor/editor.api.js";
// the features of the editor that the page uses (the editor API alone has none of them)
import "monaco-editor/features/bracketMatching/register.js";
import "monaco-editor/features/clipboard/register.js";
import "monaco-editor/features/comment/register.js";
import "monaco-editor/features/contextmenu/register.js";
import "monaco-editor/features/cursorUndo/register.js";
import "monaco-editor/features/find/register.js";
import "monaco-editor/features/folding/register.js";
import "monaco-editor/features/gotoLine/register.js";
import "monaco-editor/features/hover/register.js";
import "monaco-editor/features/indentation/register.js";
import "monaco-editor/features/linesOperations/register.js";
import "monaco-editor/features/multicursor/register.js";
import "monaco-editor/features/quickCommand/register.js";
import "monaco-editor/features/smartSelect/register.js";
import "monaco-editor/features/suggest/register.js";
import "monaco-editor/features/toggleTabFocusMode/register.js";
import "monaco-editor/features/wordHighlighter/register.js";
import "monaco-editor/features/wordOperations/register.js";

import * as lamaLanguage from "./lama-language.js";
import { examples } from "./examples.js";
import * as fragment from "./fragment.js";
import { SmView, spanRange, utf16Column } from "./sm-view.js";
import { StateView, spanText } from "./debug-view.js";

// a run longer than this is stopped, as one whose output is longer than OUTPUT_LIMIT characters
const TIME_LIMIT = 20000;
const OUTPUT_LIMIT = 200000;
const STORAGE_KEY = "lama-sandbox";
const LOADING = "Loading the compiler…";
// the stack machine code follows the program while it is shown: it is compiled again this long
// after the last change
const SM_DELAY = 600;

self.MonacoEnvironment = { getWorkerUrl: () => "editor.worker.js" };

const $ = (id) => document.getElementById(id);
const runButton = $("run");
const stopButton = $("stop");
const inputBox = $("input");
const outputBox = $("output");
const statusLine = $("status");
const exampleList = $("example");
const shareButton = $("share");
const shareLink = $("share-link");
const debugButton = $("debug");

const mode = () => document.querySelector('input[name="mode"]:checked').value;
const setMode = (m) => {
  document.querySelector(`input[name="mode"][value="${m === "s" ? "s" : "i"}"]`).checked = true;
};

// What the page starts with: the program of the URL fragment, the last one edited here, or the
// first example
function initialProgram() {
  const fromFragment = fragment.parse(location.hash);
  if (fromFragment) return fromFragment;
  try {
    const saved = JSON.parse(localStorage.getItem(STORAGE_KEY));
    if (saved && typeof saved.code === "string") return saved;
  } catch (_) {
    // no storage
  }
  return { code: examples[0].source, input: examples[0].input, mode: "i" };
}

lamaLanguage.register(monaco);
const initial = initialProgram();
const editor = monaco.editor.create($("editor"), {
  value: initial.code,
  language: lamaLanguage.id,
  theme: lamaLanguage.id,
  ariaLabel: "Program (Ctrl+Enter runs it; Ctrl+M switches the Tab key between indenting and moving the focus)",
  automaticLayout: true,
  minimap: { enabled: false },
  scrollBeyondLastLine: false,
  fontFamily: 'ui-monospace, SFMono-Regular, Menlo, Consolas, "DejaVu Sans Mono", "Liberation Mono", monospace',
  fontSize: 14,
  tabSize: 2,
  insertSpaces: true,
  wordBasedSuggestions: "currentDocument",
  renderLineHighlight: "line",
  fixedOverflowWidgets: true,
  // the breakpoints of the debugger
  glyphMargin: true,
  // on a narrow screen, as the page (sandbox.css)
  wordWrap: matchMedia("(max-width: 47.99rem)").matches ? "on" : "off",
});
inputBox.value = initial.input || "";
setMode(initial.mode);

function current() {
  return { code: editor.getValue(), input: inputBox.value, mode: mode() };
}

function save() {
  try {
    localStorage.setItem(STORAGE_KEY, JSON.stringify(current()));
  } catch (_) {
    // no storage
  }
}

editor.onDidChangeModelContent(save);
inputBox.addEventListener("input", save);
for (const radio of document.querySelectorAll('input[name="mode"]')) radio.addEventListener("change", save);

// Replaces the program (as an edit, which Ctrl+Z undoes) and the input
function load({ code, input, mode: m }) {
  const model = editor.getModel();
  editor.pushUndoStop();
  editor.executeEdits("load", [{ range: model.getFullModelRange(), text: code }]);
  editor.pushUndoStop();
  editor.setPosition({ lineNumber: 1, column: 1 });
  editor.revealLine(1);
  inputBox.value = input || "";
  if (m) setMode(m);
  save();
}

window.addEventListener("hashchange", () => {
  const fromFragment = fragment.parse(location.hash);
  if (fromFragment) load(fromFragment);
});

for (const example of examples) {
  const option = document.createElement("option");
  option.value = example.name;
  option.textContent = example.title;
  exampleList.append(option);
}
exampleList.addEventListener("change", () => {
  const example = examples.find((e) => e.name === exampleList.value);
  if (example) {
    load({ code: example.source, input: example.input });
    setStatus(`Loaded the example "${example.title}".`);
  }
  exampleList.value = "";
});

// The runs

function setStatus(text) {
  statusLine.textContent = text;
}

// The output is shown once per frame, however often the worker sends it: a span for every piece of
// the standard output or of the standard error, in their order
let outputLength = 0;
let pendingOutput = [];
let outputFrame = 0;

function appendOutput(fd, text) {
  outputLength += text.length;
  pendingOutput.push({ fd, text });
  if (!outputFrame) outputFrame = requestAnimationFrame(showOutput);
}

function showOutput() {
  cancelAnimationFrame(outputFrame);
  outputFrame = 0;
  for (const { fd, text } of pendingOutput) {
    const last = outputBox.lastChild;
    const className = fd === 2 ? "stderr" : "stdout";
    if (last && last.className === className) last.firstChild.appendData(text);
    else {
      const span = document.createElement("span");
      span.className = className;
      span.textContent = text;
      outputBox.append(span);
    }
  }
  pendingOutput = [];
  outputBox.scrollTop = outputBox.scrollHeight;
}

function clearOutput() {
  cancelAnimationFrame(outputFrame);
  outputFrame = 0;
  pendingOutput = [];
  outputLength = 0;
  outputBox.replaceChildren();
}

function appendNote(text) {
  showOutput();
  const span = document.createElement("span");
  span.className = "note";
  span.textContent = text;
  outputBox.append(span);
  outputBox.scrollTop = outputBox.scrollHeight;
}

// Every run is in a worker of its own, started while the page waits for the run: a run starts
// afresh (as lama.js has it), and Stop, the time limit and the output limit terminate the worker
class Runner {
  constructor() {
    this.run = null;
    this.start();
  }

  // a new worker, which loads the compiler
  start() {
    this.ready = false;
    this.pending = null;
    this.worker = new Worker("run-worker.js");
    this.worker.onmessage = (event) => this.message(event.data);
    this.worker.onerror = (event) => {
      event.preventDefault();
      const reason = `The sandbox failed: ${event.message || "the worker could not be started"}.`;
      if (this.run) this.finish(reason);
      else setStatus(reason);
    };
  }

  message(data) {
    if (data.type === "ready") {
      this.ready = true;
      if (this.pending) {
        this.worker.postMessage(this.pending);
        this.pending = null;
      } else if (!this.run && statusLine.textContent === LOADING) setStatus("Ready: Ctrl+Enter runs the program.");
    } else if (data.type === "output" && this.run) {
      for (const { fd, text } of data.chunks) appendOutput(fd, text);
      if (outputLength > OUTPUT_LIMIT) this.stop(`Stopped: the output is longer than ${OUTPUT_LIMIT.toLocaleString("en")} characters.`);
    } else if (data.type === "done" && this.run) {
      const seconds = (data.time / 1000).toFixed(2);
      this.finish(`Exit code ${data.exitCode} (${seconds} s, ${this.run.mode === "s" ? "lamac -s" : "lamac -i"}).`, data.exitCode);
    }
  }

  submit(source, input, m) {
    clearOutput();
    this.run = { mode: m };
    this.timer = setTimeout(() => this.stop(`Stopped: the program ran longer than ${TIME_LIMIT / 1000} s.`), TIME_LIMIT);
    const request = { source, input, mode: m };
    if (this.ready) this.worker.postMessage(request);
    else this.pending = request;
    runButton.disabled = true;
    debugButton.disabled = true;
    stopButton.disabled = false;
    outputBox.setAttribute("aria-busy", "true");
    setStatus("Running…");
  }

  stop(reason) {
    if (!this.run) return;
    appendNote(reason);
    this.finish(reason);
  }

  // the end of a run: its worker is terminated (with the program, if it still runs), and the next
  // one is started
  finish(text, exitCode) {
    showOutput();
    clearTimeout(this.timer);
    this.run = null;
    this.worker.terminate();
    this.start();
    runButton.disabled = false;
    debugButton.disabled = false;
    stopButton.disabled = true;
    outputBox.removeAttribute("aria-busy");
    $("exit-code").textContent = exitCode === undefined ? "" : String(exitCode);
    $("exit-code").className = exitCode === 0 ? "ok" : exitCode === undefined ? "" : "failed";
    setStatus(text);
  }
}

const runner = new Runner();

function run() {
  if (runner.run) return;
  if (debug.active) debug.stop("Stopped debugging.");
  $("exit-code").textContent = "";
  showTab($("tab-output"));
  runner.submit(editor.getValue(), inputBox.value, mode());
}

runButton.addEventListener("click", run);
stopButton.addEventListener("click", () => {
  if (debug.active) debug.stop("Stopped debugging.");
  else runner.stop("Stopped.");
});
editor.addCommand(monaco.KeyMod.CtrlCmd | monaco.KeyCode.Enter, run);
document.addEventListener("keydown", (event) => {
  if ((event.ctrlKey || event.metaKey) && event.key === "Enter") {
    event.preventDefault();
    run();
  }
});

// Share: the URL of the page with the program, the input and the mode in its fragment
shareButton.addEventListener("click", async () => {
  history.replaceState(null, "", fragment.format(current()));
  shareLink.value = location.href;
  shareLink.hidden = false;
  shareLink.select();
  try {
    await navigator.clipboard.writeText(location.href);
    setStatus("The link to this program is copied to the clipboard.");
  } catch (_) {
    setStatus("The link to this program is in the box next to Share.");
  }
});

// The tabs: the output of the runs, and the stack machine code of the program

const tabs = [$("tab-output"), $("tab-sm")];
const smShown = () => !$("panel-sm").hidden;

function showTab(tab) {
  for (const t of tabs) {
    const on = t === tab;
    t.setAttribute("aria-selected", String(on));
    t.tabIndex = on ? 0 : -1;
    $(t.getAttribute("aria-controls")).hidden = !on;
  }
  $("output-info").classList.toggle("off", tab !== $("tab-output"));
  if (smShown()) {
    compiler.request();
    linkCursor();
  } else decorate(linkDecorations, null);
}

for (const tab of tabs) {
  tab.addEventListener("click", () => showTab(tab));
  tab.addEventListener("keydown", (event) => {
    const at = tabs.indexOf(tab);
    const to = { ArrowRight: at + 1, ArrowLeft: at - 1, Home: 0, End: tabs.length - 1 }[event.key];
    if (to === undefined) return;
    event.preventDefault();
    const next = tabs[(to + tabs.length) % tabs.length];
    showTab(next);
    next.focus();
  });
}

// The spans of the code in the program: decorations of the editor
const hoverDecorations = editor.createDecorationsCollection();
const selectDecorations = editor.createDecorationsCollection();
const linkDecorations = editor.createDecorationsCollection();

function decorate(collection, range, className) {
  collection.set(
    range
      ? [
          {
            range,
            options: {
              inlineClassName: className,
              overviewRuler: { color: "rgba(109, 63, 160, 0.6)", position: monaco.editor.OverviewRulerLane.Center },
              stickiness: monaco.editor.TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges,
            },
          },
        ]
      : [],
  );
}

const smView = new SmView({
  list: $("sm-code"),
  onHover: (range) => decorate(hoverDecorations, range, "sm-source-hover"),
  onSelect: (range) => {
    decorate(selectDecorations, range, "sm-source-selected");
    if (range) editor.revealRangeInCenterIfOutsideViewport(range);
  },
});
$("sm-code").addEventListener("keydown", (event) => {
  // F9: the breakpoint of the instruction selected
  if (event.key === "F9" && smView.selected) {
    event.preventDefault();
    event.stopPropagation();
    smView.toggleBreakpoint(Number(smView.selected.id.slice("sm-".length)));
  }
});

// the instructions of the expression around the cursor
function linkCursor() {
  const position = smShown() ? editor.getPosition() : null;
  decorate(linkDecorations, smView.linkAt(position), "sm-source-linked");
}
editor.onDidChangeCursorPosition(linkCursor);

const smStatus = (text) => {
  $("sm-status").textContent = text;
};

// The compilations of the program into the stack machine code, as the runs, each in a worker of its
// own (lama.sm): one at a time, a newer one stops an older one
class Compiler {
  constructor() {
    this.worker = null;
    this.compiled = null; // the program whose code is shown
    this.busy = null; // the program being compiled
    this.timer = 0;
  }

  start() {
    this.ready = false;
    this.pending = null;
    this.worker = new Worker("run-worker.js");
    this.worker.onmessage = (event) => this.message(event.data);
    this.worker.onerror = (event) => {
      event.preventDefault();
      this.busy = null;
      smStatus(`The sandbox failed: ${event.message || "the worker could not be started"}.`);
    };
  }

  message(data) {
    if (data.type === "ready") {
      this.ready = true;
      if (this.pending) {
        this.worker.postMessage(this.pending);
        this.pending = null;
      }
    } else if (data.type === "sm" && this.busy !== null) {
      const source = this.busy;
      this.busy = null;
      this.worker.terminate();
      this.start();
      this.show(source, data);
    }
  }

  // compiles the program in the editor, unless its code is shown or being made (or that of the
  // debugger, -s)
  request() {
    clearTimeout(this.timer);
    if (debug.active && debug.mode === "s") return;
    const source = editor.getValue();
    if (source === this.compiled || source === this.busy) return;
    if (!this.worker || this.busy !== null) {
      if (this.worker) this.worker.terminate();
      this.start();
    }
    this.busy = source;
    const request = { task: "sm", source };
    if (this.ready) this.worker.postMessage(request);
    else this.pending = request;
    smStatus("Compiling…");
  }

  // after a change of the program
  changed() {
    clearTimeout(this.timer);
    smView.setActive(editor.getValue() === this.compiled);
    if (smShown()) this.timer = setTimeout(() => this.request(), SM_DELAY);
  }

  show(source, { sm, stderr, exitCode, time }) {
    this.compiled = source;
    const messages = $("sm-messages");
    messages.textContent = stderr;
    messages.hidden = stderr === "";
    smView.show(sm, source);
    smView.setActive(editor.getValue() === source);
    const seconds = (time / 1000).toFixed(2);
    if (sm) {
      const n = sm.declarations.length + sm.functions.reduce((n, f) => n + f.instructions.length, 0);
      const f = sm.functions.length;
      smStatus(`${n} instructions in ${f} function${f === 1 ? "" : "s"} (lamac -s, ${seconds} s).`);
    } else smStatus(`The program does not compile: exit code ${exitCode} (${seconds} s).`);
    linkCursor();
  }
}

const compiler = new Compiler();
editor.onDidChangeModelContent(() => compiler.changed());

// The debugger

// The breakpoints at lines of the program: decorations in the margin of the editor, which follow
// the edits. A click in the margin sets or clears one, F9 at the line of the cursor
const breakpoints = editor.createDecorationsCollection();
const breakpointHint = editor.createDecorationsCollection();

function breakpointLines() {
  return [...new Set(breakpoints.getRanges().map((r) => r.startLineNumber))].sort((a, b) => a - b);
}

function toggleBreakpoint(line) {
  const lines = new Set(breakpointLines());
  if (lines.has(line)) lines.delete(line);
  else lines.add(line);
  breakpoints.set(
    [...lines].map((l) => ({
      range: new monaco.Range(l, 1, l, 1),
      options: {
        glyphMarginClassName: "dbg-breakpoint",
        glyphMarginHoverMessage: { value: "Breakpoint: click to clear" },
        stickiness: monaco.editor.TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges,
        overviewRuler: { color: "#c4161c", position: monaco.editor.OverviewRulerLane.Left },
      },
    })),
  );
}

editor.onMouseDown((event) => {
  if (event.target.type === monaco.editor.MouseTargetType.GUTTER_GLYPH_MARGIN && event.target.position) toggleBreakpoint(event.target.position.lineNumber);
});
editor.onMouseMove((event) => {
  const line = event.target.type === monaco.editor.MouseTargetType.GUTTER_GLYPH_MARGIN && event.target.position ? event.target.position.lineNumber : 0;
  breakpointHint.set(
    line && !breakpointLines().includes(line)
      ? [{ range: new monaco.Range(line, 1, line, 1), options: { glyphMarginClassName: "dbg-breakpoint-hint" } }]
      : [],
  );
});
editor.onMouseLeave(() => breakpointHint.clear());

// The step of the debugger in the program: its expression (and, -i, the value of an expression
// evaluated), its line, and the call of a frame selected in the call stack
const stepDecorations = editor.createDecorationsCollection();
const frameDecorations = editor.createDecorationsCollection();

const commands = ["dbg-restart", "dbg-back", "dbg-step", "dbg-over", "dbg-out", "dbg-continue"].map($);
const slider = $("dbg-slider");
const by = () => document.querySelector('input[name="dbg-by"]:checked').value;

const stateView = new StateView({
  container: $("state-pane"),
  onExpand: (step, id) => debug.expand(step, id),
  onFrame: (selected) => debug.showFrame(selected),
});

/* A session of the debugger, in a Web Worker of its own (lama.debug, see run-worker.js): it runs
   the program once to its end when it starts, then shows the state of the steps that the commands,
   the slider and the keys go to. The commands are sent to the worker in their order, and each
   shows its step; the slider sends the step it is at when the worker has answered the one before */
class Debugger {
  constructor() {
    this.worker = null;
    this.info = null; // the session: {total, limited, failure, mode, ...}
    this.waiting = 0; // the requests sent and not answered
    this.slid = null; // the step of the slider, while the worker is busy
    this.step = 0;
  }

  get active() {
    return this.worker !== null;
  }

  get mode() {
    return this.source === null ? null : this.runMode;
  }

  start() {
    if (runner.run) return;
    if (this.active) this.stop();
    this.source = editor.getValue();
    this.lines = this.source.split("\n");
    this.input = inputBox.value;
    this.runMode = mode();
    this.info = null;
    this.step = 0;
    this.waiting = 0;
    this.worker = new Worker("run-worker.js");
    this.worker.onmessage = (event) => this.message(event.data);
    this.worker.onerror = (event) => {
      event.preventDefault();
      this.stop(`The debugger failed: ${event.message || "the worker could not be started"}.`);
    };
    $("dbg-by-step").textContent = this.runMode === "s" ? "instruction" : "expression";
    document.querySelector(".panes").classList.add("debugging");
    $("debugbar").hidden = false;
    $("state-pane").hidden = false;
    stateView.clear();
    $("state-pane").textContent = "Running the program to its end…";
    for (const c of commands) c.disabled = true;
    slider.disabled = true;
    stopButton.disabled = false;
    clearOutput();
    $("exit-code").textContent = "";
    setStatus(`Debugging (${this.runMode === "s" ? "lamac -s" : "lamac -i"}): running the program to its end…`);
  }

  // Leaves the debugger, with the status text
  stop(text) {
    if (!this.active) return;
    this.worker.terminate();
    this.worker = null;
    this.info = null;
    this.source = null;
    document.querySelector(".panes").classList.remove("debugging");
    $("debugbar").hidden = true;
    $("state-pane").hidden = true;
    stateView.clear();
    stepDecorations.clear();
    frameDecorations.clear();
    smView.setCurrent(null);
    smView.setFrame(null);
    runButton.disabled = false;
    debugButton.disabled = false;
    stopButton.disabled = true;
    if (text) setStatus(text);
    if (smShown()) compiler.request();
  }

  // a request whose answer is the state of a step
  send(request) {
    if (!this.worker) return;
    this.waiting++;
    $("debugbar").classList.add("busy");
    this.worker.postMessage(request);
  }

  // the parts of a value of the snapshot of the step
  expand(step, id) {
    if (this.worker) this.worker.postMessage({ task: "expand", step, id });
  }

  message(data) {
    if (data.type === "ready") {
      this.worker.postMessage({ task: "debug", source: this.source, input: this.input, mode: this.runMode });
      return;
    }
    if (data.type === "debug") {
      this.started(data);
      return;
    }
    if (data.type === "expanded") {
      stateView.addNodes(data.step, data.nodes);
      return;
    }
    if (data.type !== "state") return;
    this.waiting = Math.max(0, this.waiting - 1);
    if (this.waiting === 0) $("debugbar").classList.remove("busy");
    if (this.slid !== null && this.waiting === 0) {
      const step = this.slid;
      this.slid = null;
      if (step !== data.step) this.send({ task: "goto", step });
    }
    this.show(data);
  }

  // The answer to the start: the session, or the error of the compiler
  started(data) {
    const seconds = (data.time / 1000).toFixed(2);
    if (!data.ok) {
      appendOutput(2, data.stderr);
      showOutput();
      $("exit-code").textContent = String(data.exitCode);
      $("exit-code").className = "failed";
      showTab($("tab-output"));
      this.stop(`The program does not compile: exit code ${data.exitCode} (${seconds} s).`);
      return;
    }
    this.info = data;
    // the state of the step 1 follows
    this.waiting = 1;
    slider.max = String(data.total);
    slider.value = "1";
    slider.disabled = false;
    if (data.mode === "s") {
      smView.show(data.sm, this.source);
      smView.setActive(true);
      compiler.compiled = this.source;
      $("sm-messages").textContent = data.stderr;
      $("sm-messages").hidden = data.stderr === "";
      $("sm-status").textContent = "The code that the debugger runs (lamac -s).";
      showTab($("tab-sm"));
    } else showTab($("tab-output"));
    const steps = data.total.toLocaleString("en");
    setStatus(
      data.limited
        ? `Debugging: the first ${steps} steps (the program runs longer; ${seconds} s).`
        : `Debugging: ${steps} steps (${seconds} s). F11 steps, F10 steps over, Shift+F11 steps out, F5 continues, F8 steps back.`,
    );
  }

  // Shows the state of a step
  show(state) {
    const info = this.info;
    this.step = state.step;
    this.state = state;
    slider.value = String(state.step);
    $("dbg-position").innerHTML = "";
    const b = document.createElement("b");
    b.textContent = state.step.toLocaleString("en");
    $("dbg-position").append("step ", b, ` of ${info.total.toLocaleString("en")}`);
    const first = state.step === 1;
    const last = state.step === info.total;
    $("dbg-restart").disabled = first;
    $("dbg-back").disabled = first;
    for (const id of ["dbg-step", "dbg-over", "dbg-out", "dbg-continue"]) $(id).disabled = last;

    // the program: the expression and its line
    const range = state.span ? spanRange(this.lines, state.span) : null;
    const decorations = [];
    if (range) {
      const kind = state.kind === "after" ? "dbg-after-span" : state.kind === "fail" || (last && info.failure) ? "dbg-fail-span" : "dbg-current-span";
      const options = { className: kind, stickiness: monaco.editor.TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges };
      if (state.kind === "after" && "value" in state.snapshot) {
        const v = state.snapshot.value;
        const text = typeof v === "number" ? String(v) : state.snapshot.heap[v.r].preview;
        options.after = { content: ` ⇒ ${text}`, inlineClassName: "dbg-inline-value" };
      }
      decorations.push({ range, options });
      decorations.push({
        range: new monaco.Range(range.startLineNumber, 1, range.startLineNumber, 1),
        options: {
          isWholeLine: true,
          className: "dbg-current-line",
          linesDecorationsClassName: "dbg-arrow",
          overviewRuler: { color: "#d8b93b", position: monaco.editor.OverviewRulerLane.Full },
        },
      });
    }
    stepDecorations.set(decorations);
    if (range) editor.revealRangeInCenterIfOutsideViewport(range);
    if (info.mode === "s") smView.setCurrent(state.index);

    // the state, and the output so far
    const context = {
      lines: this.lines,
      utf16Column,
      input: this.input.endsWith("\n") || this.input === "" ? this.input : this.input + "\n",
      instruction: (index) => (smView.byIndex.get(index) ? smView.byIndex.get(index).title : ""),
      spanOf: (index) => {
        const row = smView.byIndex.get(index);
        return row && row.dataset.span ? row.dataset.span.split(/[:-]/).map(Number) : null;
      },
    };
    stateView.show(state, info, context);
    clearOutput();
    if (state.snapshot.output) appendOutput(1, state.snapshot.output);
    if (last && info.failure) appendOutput(2, info.failure + "\n");
    showOutput();
    $("exit-code").textContent = last ? String(info.exitCode) : "";
    $("exit-code").className = last ? (info.exitCode === 0 ? "ok" : "failed") : "";
  }

  // The call of the frame selected in the call stack (null: the innermost one, the step)
  showFrame(selected) {
    if (!selected || !this.state) {
      frameDecorations.clear();
      if (this.info && this.info.mode === "s") smView.setFrame(null);
      return;
    }
    const { frame } = selected;
    let span = frame.call;
    if (this.info.mode === "s") {
      smView.setFrame(frame.index);
      const row = smView.byIndex.get(frame.index);
      span = row && row.dataset.span ? row.dataset.span.split(/[:-]/).map(Number) : null;
    }
    const range = span ? spanRange(this.lines, span) : null;
    frameDecorations.set(range ? [{ range, options: { className: "dbg-frame-span" } }] : []);
    if (range) editor.revealRangeInCenterIfOutsideViewport(range);
  }

  // A command of the debugger: "step", "over", "out", "continue", "back" (the step back, by the
  // granularity chosen) or "restart"
  command(name) {
    if (!this.info) return;
    if (name === "restart") return this.goto(1);
    const back = name === "back";
    this.send({
      task: "command",
      command: back ? "step" : name,
      back,
      by: by(),
      breakpoints: { lines: breakpointLines(), instructions: [...smView.breakpoints] },
    });
  }

  goto(step) {
    if (!this.info) return;
    if (this.waiting > 0) this.slid = step;
    else this.send({ task: "goto", step });
  }
}

const debug = new Debugger();

debugButton.addEventListener("click", () => debug.start());
$("dbg-close").addEventListener("click", () => debug.stop("Stopped debugging."));
for (const [id, name] of [
  ["dbg-restart", "restart"],
  ["dbg-back", "back"],
  ["dbg-step", "step"],
  ["dbg-over", "over"],
  ["dbg-out", "out"],
  ["dbg-continue", "continue"],
]) {
  $(id).addEventListener("click", () => debug.command(name));
}
slider.addEventListener("input", () => debug.goto(Number(slider.value)));

// Editing the program, its input or the interpreter ends the debugging
editor.onDidChangeModelContent(() => {
  if (debug.active) debug.stop("Stopped debugging: the program was changed.");
});
inputBox.addEventListener("input", () => {
  if (debug.active) debug.stop("Stopped debugging: the input was changed.");
});
for (const radio of document.querySelectorAll('input[name="mode"]')) {
  radio.addEventListener("change", () => {
    if (debug.active) debug.stop("Stopped debugging: the interpreter was changed.");
  });
}

// The keys of the debugger, as in VS Code: F5 starts it or continues, Shift+F5 stops it,
// Ctrl+Shift+F5 restarts; F10 steps over, F11 steps, Shift+F11 steps out, F8 steps back; F9 sets or
// clears a breakpoint at the line of the cursor. Taken before the editor and the browser have them
document.addEventListener(
  "keydown",
  (event) => {
    const key = event.key;
    if (!["F5", "F8", "F9", "F10", "F11"].includes(key) || event.altKey) return;
    const ctrl = event.ctrlKey || event.metaKey;
    let action = null;
    if (key === "F5") {
      if (ctrl && event.shiftKey) action = () => (debug.active ? debug.command("restart") : debug.start());
      else if (event.shiftKey) action = () => debug.stop("Stopped debugging.");
      else if (!ctrl) action = () => (debug.info ? debug.command("continue") : debug.active ? null : debug.start());
    } else if (key === "F9" && !ctrl && !event.shiftKey) {
      action = () => toggleBreakpoint(editor.getPosition().lineNumber);
    } else if (!ctrl && debug.info) {
      if (key === "F10" && !event.shiftKey) action = () => debug.command("over");
      else if (key === "F11") action = () => debug.command(event.shiftKey ? "out" : "step");
      else if (key === "F8" && !event.shiftKey) action = () => debug.command("back");
    }
    if (!action) return;
    event.preventDefault();
    event.stopPropagation();
    action();
  },
  true,
);

editor.focus();
