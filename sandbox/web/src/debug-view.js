// The state panel of the debugger: the state of the program at the step shown (a snapshot of
// lama.debug, see ../lama.js and ../../Sandbox_debug.ml), the operand stack (-s) or the value of the
// expression (-i), the call stack and the variables of the frame selected, the globals, the input
// read and the output written so far.
//
// A value of a snapshot is an integer, or {r: id}, a node of its heap: an expandable tree here. A
// node that the snapshot shares (the same value in several places) has its number, #id, and a value
// inside itself is shown as ↺ #id, which does not expand. The parts of a node deeper than the
// snapshot are asked for when it is expanded (onExpand).

const element = (tag, className, ...children) => {
  const e = document.createElement(tag);
  if (className) e.className = className;
  e.append(...children.filter((c) => c !== null && c !== undefined));
  return e;
};

// The text of the program at a span [line, column, line, column] (byte columns, see sm-view.js), on
// one line, shortened
export function spanText(lines, span, utf16Column, max = 60) {
  if (!span) return "";
  const [l1, c1, l2, c2] = span;
  const first = lines[l1 - 1] || "";
  const from = utf16Column(first, c1) - 1;
  let text = l1 === l2 ? first.slice(from, utf16Column(first, c2) - 1) : first.slice(from).trimEnd() + " …";
  text = text.replace(/\s+/g, " ");
  return text.length > max ? text.slice(0, max - 1) + "…" : text;
}

// the ids of the nodes that a snapshot refers to more than once
function sharedIds(snapshot) {
  const counts = new Map();
  const visit = (v) => {
    if (typeof v !== "object" || v === null || v.r === undefined) return;
    counts.set(v.r, (counts.get(v.r) || 0) + 1);
  };
  const values = [];
  if (snapshot.stack) values.push(...snapshot.stack);
  if ("value" in snapshot) values.push(snapshot.value);
  for (const f of snapshot.frames) for (const list of [f.args, f.locals, f.captured]) for (const x of list) values.push(x.value);
  for (const x of snapshot.globals) values.push(x.value);
  for (const node of Object.values(snapshot.heap)) {
    if (node.items) values.push(...node.items);
    if (node.captured) values.push(...node.captured.map((c) => c.value));
  }
  values.forEach(visit);
  return new Set([...counts].filter(([, n]) => n > 1).map(([id]) => id));
}

const plural = (n, word) => `${n} ${word}${n === 1 ? "" : "s"}`;

export class StateView {
  // container: the element of the panel; onExpand(step, id): asks for the parts of a node;
  // onFrame(frame | null): the frame selected in the call stack (null: the innermost one)
  constructor({ container, onExpand, onFrame }) {
    this.container = container;
    this.onExpand = onExpand;
    this.onFrame = onFrame;
    this.expanded = new Set(); // the paths of the nodes expanded, kept from step to step
    this.pending = new Set(); // the nodes asked for
    this.state = null;
    this.frame = 0;
  }

  clear() {
    this.container.replaceChildren();
    this.state = null;
  }

  // Shows the state of a step: state is the answer of the worker ({step, snapshot, span, kind,
  // index, ...}); info that of the start of the session ({total, limited, limit, failure, mode,
  // exitCode}); context: {lines (of the program), utf16Column, instruction(index): its text}
  show(state, info, context) {
    const sameStep = this.state && this.state.step === state.step;
    this.state = state;
    this.info = info;
    this.context = context;
    if (!sameStep) this.frame = 0;
    this.render();
  }

  // the parts of a node that the worker gives (expand)
  addNodes(step, nodes) {
    if (!this.state || this.state.step !== step) return;
    Object.assign(this.state.snapshot.heap, nodes);
    for (const id of Object.keys(nodes)) this.pending.delete(Number(id));
    this.render();
  }

  render() {
    const { state, info, context } = this;
    const s = state.snapshot;
    this.shared = sharedIds(s);
    const scroll = this.container.scrollTop;
    const parts = [];
    const what = spanText(context.lines, state.span, context.utf16Column);
    const head = element("div", "dbg-summary");
    if (info.mode === "s") {
      const insn = context.instruction(state.index);
      const code = element("code", "dbg-insn", insn.length > 48 ? insn.slice(0, 47) + "…" : insn);
      code.title = insn;
      head.append(element("span", "dbg-what", "Before ", code));
      if (what) head.append(element("span", "dbg-where", " of ", element("code", null, what)));
    } else {
      const verb = { before: "Evaluates ", after: "Evaluated ", fail: "Fails: " }[state.kind];
      head.append(element("span", "dbg-what", verb, element("code", null, what || "(no expression)")));
    }
    parts.push(head);
    const last = state.step === info.total;
    if (last && info.failure) parts.push(element("p", "dbg-failure", info.failure));
    else if (last && info.limited)
      parts.push(element("p", "dbg-note", `The program runs longer than ${info.limit.toLocaleString("en")} steps: the debugger has its first ${info.limit.toLocaleString("en")}.`));
    else if (last) parts.push(element("p", "dbg-note", `The program ends after this step, with exit code ${info.exitCode}.`));

    if (info.mode === "i" && state.kind === "after") {
      parts.push(this.section("Value", "value" in s ? this.values([{ name: what, value: s.value }], "value") : element("p", "dbg-empty", "none: the expression is evaluated for its effect")));
    }
    if (info.mode === "s") {
      const more = s.stackSize > s.stack.length ? element("p", "dbg-empty", `… ${s.stackSize - s.stack.length} more`) : null;
      const list = s.stack.length === 0 ? element("p", "dbg-empty", "empty") : this.values(s.stack.map((value, i) => ({ name: i === 0 ? "top" : String(i), value })), "stack", "dbg-stack");
      parts.push(this.section(`Operand stack (${plural(s.stackSize, "value")}, the top first)`, list, more));
    }

    // the call stack
    const frames = element("ol", "dbg-frames");
    frames.setAttribute("aria-label", "Call stack, the innermost call first");
    s.frames.forEach((f, i) => {
      const where =
        info.mode === "s"
          ? spanText(context.lines, context.spanOf(f.index), context.utf16Column, 30)
          : i === s.frames.length - 1
            ? ""
            : spanText(context.lines, f.call, context.utf16Column, 30);
      const args = f.args.map((a) => `${a.name} = ${this.preview(a.value)}`).join(", ");
      const button = element("button", "dbg-frame", element("span", "dbg-frame-name", f.name, args ? ` (${args})` : ""), where ? element("span", "dbg-frame-where", where) : null);
      button.type = "button";
      button.setAttribute("aria-pressed", String(i === this.frame));
      button.addEventListener("click", () => {
        this.frame = i;
        this.render();
      });
      frames.append(element("li", null, button));
    });
    const moreFrames = s.framesSize > s.frames.length ? element("p", "dbg-empty", `… ${s.framesSize - s.frames.length} more`) : null;
    parts.push(this.section(`Call stack (${plural(s.framesSize, "frame")})`, frames, moreFrames));

    const frame = s.frames[Math.min(this.frame, s.frames.length - 1)];
    const groups = [
      ["Arguments", frame.args, "args"],
      ["Locals", frame.locals, "locals"],
      ["Captured", frame.captured, "captured"],
    ];
    const frameBody = element("div", "dbg-frame-vars");
    for (const [title, list, key] of groups) {
      if (list.length === 0) continue;
      frameBody.append(element("h4", null, title), this.values(list, `f${this.frame}:${key}`));
    }
    if (frameBody.childElementCount === 0) frameBody.append(element("p", "dbg-empty", "no variables"));
    parts.push(this.section(`Variables of ${frame.name}`, frameBody));
    parts.push(this.section("Globals", s.globals.length === 0 ? element("p", "dbg-empty", "none") : this.values(s.globals, "globals")));

    // the input and the output
    const input = element("pre", "dbg-io", element("span", "dbg-read", s.input || ""), element("span", "dbg-unread", context.input.slice((s.input || "").length)));
    parts.push(this.section("Input (read so far, and the rest)", input));
    parts.push(this.section("Output so far", element("pre", "dbg-io", s.output || "")));

    this.container.replaceChildren(...parts);
    this.container.scrollTop = scroll;
    this.onFrame(this.frame === 0 ? null : { frame, index: this.frame });
  }

  section(title, ...content) {
    return element("section", "dbg-section", element("h3", null, title), ...content);
  }

  // a one-line text of a value
  preview(v) {
    if (typeof v === "number") return String(v);
    const node = this.state.snapshot.heap[v.r];
    return node ? node.preview : "?";
  }

  // A list of named values, each a tree
  values(list, key, className) {
    const ul = element("ul", "dbg-values" + (className ? " " + className : ""));
    ul.setAttribute("role", "tree");
    list.forEach(({ name, value }, i) => ul.append(this.item(name, value, `${key}:${i}`, [])));
    return ul;
  }

  // The tree item of a value with a name; path: the ids of the nodes around it
  item(name, value, key, path) {
    const li = element("li", "dbg-item");
    li.setAttribute("role", "treeitem");
    const label = element("span", "dbg-name", name);
    if (typeof value === "number") {
      li.append(element("span", "dbg-row", element("span", "dbg-toggle-space"), label, element("span", "dbg-int", String(value))));
      return li;
    }
    const id = value.r;
    const node = this.state.snapshot.heap[id];
    if (!node) return li;
    const badge = this.shared.has(id) ? element("span", "dbg-id", `#${id}`) : null;
    if (path.includes(id)) {
      li.append(element("span", "dbg-row", element("span", "dbg-toggle-space"), label, element("span", "dbg-cycle", `↺ #${id}`, element("span", "dbg-kind", " (the value around it)"))));
      return li;
    }
    const children = node.kind === "closure" ? node.captured || [] : node.items || [];
    const expandable = (node.kind === "array" || node.kind === "sexp" || node.kind === "closure" || node.kind === "element") && node.size > 0;
    const open = expandable && this.expanded.has(key);
    const description = {
      array: `array of ${node.size}`,
      sexp: node.tag === "cons" ? "list cell" : node.tag,
      closure: `closure of ${node.name}`,
      builtin: `function ${node.name}`,
      string: "string",
      reference: `reference to ${node.text}`,
      element: "element of",
    }[node.kind];
    const row = element("span", "dbg-row");
    if (expandable) {
      const toggle = element("button", "dbg-toggle");
      toggle.type = "button";
      toggle.setAttribute("aria-expanded", String(open));
      toggle.setAttribute("aria-label", `${open ? "Collapse" : "Expand"} ${name}`);
      toggle.addEventListener("click", () => {
        if (this.expanded.has(key)) this.expanded.delete(key);
        else this.expanded.add(key);
        this.render();
      });
      row.append(toggle);
    } else row.append(element("span", "dbg-toggle-space"));
    row.append(label);
    if (node.kind === "string") row.append(element("span", "dbg-string", `"${node.text}"${node.size > node.text.length ? "…" : ""}`));
    else row.append(element("span", "dbg-kind", description));
    if (badge) row.append(badge);
    if (!open && node.kind !== "string" && node.kind !== "builtin" && node.kind !== "reference") row.append(element("span", "dbg-preview", node.preview));
    li.append(row);
    if (!open) return li;
    li.setAttribute("aria-expanded", "true");
    if (node.more && !node.items && !node.captured) {
      // deeper than the snapshot: its parts are asked for
      if (!this.pending.has(id)) {
        this.pending.add(id);
        this.onExpand(this.state.step, id);
      }
      li.append(element("p", "dbg-empty", "…"));
      return li;
    }
    const ul = element("ul", "dbg-values");
    ul.setAttribute("role", "group");
    const inner = [...path, id];
    if (node.kind === "closure") children.forEach((c, i) => ul.append(this.item(c.name, c.value, `${key}/${i}`, inner)));
    else children.forEach((v, i) => ul.append(this.item(node.kind === "element" ? ["aggregate", "index"][i] : `[${i}]`, v, `${key}/${i}`, inner)));
    if (node.kind !== "closure" && node.size > children.length) ul.append(element("li", "dbg-empty", `… ${node.size - children.length} more`));
    li.append(ul);
    return li;
  }
}
