// The page of the sandbox: the editor (Monaco), the controls, the runs in a Web Worker
// (run-worker.js), and the stack machine code of the program (sm-view.js). See ../../README.md.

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
import { SmView } from "./sm-view.js";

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
  $("exit-code").textContent = "";
  showTab($("tab-output"));
  runner.submit(editor.getValue(), inputBox.value, mode());
}

runButton.addEventListener("click", run);
stopButton.addEventListener("click", () => runner.stop("Stopped."));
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

  // compiles the program in the editor, unless its code is shown or being made
  request() {
    clearTimeout(this.timer);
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

editor.focus();
