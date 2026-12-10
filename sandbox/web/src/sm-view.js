// The tab "Stack machine code": the code of the stack machine that the compiler makes for the
// program (lama.sm, see ../lama.js and ../../Sandbox_sm.ml), grouped by function, each instruction
// linked to the span of the source which it is compiled from: the innermost expression. For the
// debugger, each instruction that is a step of the stack machine has a gutter where a click sets or
// clears a breakpoint, and the instruction of the step shown is marked.
//
// The spans of the compiler count lines from 1 and columns in bytes from 1, the end just after the
// last token; the editor counts columns in UTF-16 code units. A span becomes a range of the editor
// ({startLineNumber, startColumn, endLineNumber, endColumn}) with the lines of the source that was
// compiled.

// The column in UTF-16 code units of the byte column col of the line (both from 1)
export function utf16Column(line, col) {
  let bytes = 0;
  let i = 0;
  while (i < line.length && bytes < col - 1) {
    const c = line.codePointAt(i);
    bytes += c < 0x80 ? 1 : c < 0x800 ? 2 : c < 0x10000 ? 3 : 4;
    i += c >= 0x10000 ? 2 : 1;
  }
  return i + 1;
}

// The range of the editor of the span [line, column, line, column] in the lines of the source
export function spanRange(lines, [l1, c1, l2, c2]) {
  return {
    startLineNumber: l1,
    startColumn: utf16Column(lines[l1 - 1] || "", c1),
    endLineNumber: l2,
    endColumn: utf16Column(lines[l2 - 1] || "", c2),
  };
}

const before = (a, b) => a.lineNumber < b.lineNumber || (a.lineNumber === b.lineNumber && a.column <= b.column);
const start = (r) => ({ lineNumber: r.startLineNumber, column: r.startColumn });
const end = (r) => ({ lineNumber: r.endLineNumber, column: r.endColumn });

// whether the range r contains the position p (the ends included: a cursor just after an expression
// is at it) or the range q
export const containsPosition = (r, p) => before(start(r), p) && before(p, end(r));
export const containsRange = (r, q) => before(start(r), start(q)) && before(end(q), end(r));

// The innermost of the spans (keys: "l:c-l:c", values: ranges) that contains the position, or null:
// the spans of the instructions are nested or disjoint, so the smallest one
export function innermost(spans, position) {
  let best = null;
  for (const [key, range] of spans) {
    if (!containsPosition(range, position)) continue;
    if (best === null || containsRange(best.range, range)) best = { key, range };
  }
  return best;
}

const spanKey = (span) => `${span[0]}:${span[1]}-${span[2]}:${span[3]}`;

// Scrolls the list (and nothing around it) so that the row is in view; in its middle if center
function reveal(list, row, center = false) {
  const top = row.offsetTop;
  const bottom = top + row.offsetHeight;
  if (top >= list.scrollTop && bottom <= list.scrollTop + list.clientHeight) return;
  if (center) list.scrollTop = top - (list.clientHeight - row.offsetHeight) / 2;
  else if (top < list.scrollTop) list.scrollTop = top;
  else list.scrollTop = bottom - list.clientHeight;
}

// Whether the instruction is a step of the debugger: the pseudo-instructions that do nothing (the
// declarations, the labels, LINE, SLABEL) are not (see ../../Sandbox_debug.ml)
export const isStep = (text) => !/^(IMPORT|PUBLIC|EXTERN|LINE|SLABEL|LABEL|FLABEL) /.test(text);

// The text of an instruction as an element: the operation, then its arguments
function instructionText(text) {
  const element = document.createElement("span");
  element.className = "sm-text";
  const at = text.indexOf(" ");
  const op = document.createElement("span");
  op.className = "sm-op";
  op.textContent = at < 0 ? text : text.slice(0, at);
  element.append(op);
  if (at >= 0) element.append(text.slice(at));
  return element;
}

export class SmView {
  // list: the element of the code (a listbox); onHover(range | null), onSelect(range | null): the
  // span of the instruction under the mouse, or selected, as a range of the editor;
  // onBreakpoints(set): the numbers of the instructions with a breakpoint, after a change
  constructor({ list, onHover, onSelect, onBreakpoints }) {
    this.list = list;
    this.onHover = onHover;
    this.onSelect = onSelect;
    this.onBreakpoints = onBreakpoints || (() => {});
    this.breakpoints = new Set();
    this.current = null;
    this.code = null; // the texts of the instructions shown, to keep the breakpoints of the same code
    this.rows = []; // the rows of the instructions in their order on the page
    this.spans = new Map(); // span key -> range
    this.selected = null;
    this.linked = [];
    this.active = false; // whether the code is that of the program in the editor
    list.addEventListener("keydown", (event) => this.key(event));
    list.addEventListener("focus", () => {
      if (!this.selected && this.rows.length > 0) this.select(this.visibleRows()[0] || null);
    });
  }

  // Shows the code sm (lama.sm) of the program source, or nothing (null). The breakpoints stay if
  // the code is the same
  show(sm, source) {
    const lines = source.split("\n");
    this.list.replaceChildren();
    this.rows = [];
    this.byIndex = new Map();
    this.spans = new Map();
    this.selected = null;
    this.linked = [];
    this.current = null;
    this.list.removeAttribute("aria-activedescendant");
    const code = sm ? [...sm.declarations, ...sm.functions.flatMap((f) => f.instructions)].map((i) => i.text).join("\n") : null;
    if (code !== this.code && this.breakpoints.size > 0) {
      this.breakpoints = new Set();
      this.onBreakpoints(this.breakpoints);
    }
    this.code = code;
    if (!sm) return;
    const row = (instruction) => {
      const element = document.createElement("div");
      element.className = "sm-row";
      element.id = `sm-${instruction.index}`;
      element.setAttribute("role", "option");
      element.setAttribute("aria-selected", "false");
      const gutter = document.createElement("span");
      gutter.className = "sm-gutter";
      gutter.setAttribute("aria-hidden", "true");
      if (isStep(instruction.text)) {
        gutter.title = "Breakpoint: click to set or clear";
        gutter.addEventListener("mousedown", (event) => {
          event.preventDefault();
          event.stopPropagation();
          this.toggleBreakpoint(instruction.index);
        });
      } else element.classList.add("sm-nostep");
      if (this.breakpoints.has(instruction.index)) element.classList.add("sm-breakpoint");
      const number = document.createElement("span");
      number.className = "sm-number";
      number.textContent = String(instruction.index + 1);
      element.append(gutter, number, instructionText(instruction.text));
      element.title = instruction.text;
      if (instruction.span) {
        const key = spanKey(instruction.span);
        const range = spanRange(lines, instruction.span);
        this.spans.set(key, range);
        element.dataset.span = key;
        const where = document.createElement("span");
        where.className = "sm-span";
        where.textContent = key;
        element.append(where);
      } else element.classList.add("sm-nospan");
      element.addEventListener("mouseenter", () => this.hover(element));
      element.addEventListener("mouseleave", () => this.hover(null));
      element.addEventListener("mousedown", (event) => {
        event.preventDefault();
        this.list.focus({ preventScroll: true });
        this.select(element);
      });
      this.rows.push(element);
      this.byIndex.set(instruction.index, element);
      return element;
    };
    const group = (label, title, instructions, collapsed) => {
      const element = document.createElement("div");
      element.className = "sm-group";
      element.setAttribute("role", "group");
      const header = document.createElement("div");
      header.className = "sm-header";
      header.id = `sm-group-${this.list.childElementCount}`;
      element.setAttribute("aria-labelledby", header.id);
      if (collapsed) {
        const toggle = document.createElement("button");
        toggle.type = "button";
        toggle.className = "sm-toggle";
        toggle.setAttribute("aria-expanded", "false");
        toggle.textContent = label;
        toggle.addEventListener("click", () => {
          const open = toggle.getAttribute("aria-expanded") !== "true";
          toggle.setAttribute("aria-expanded", String(open));
          element.classList.toggle("sm-collapsed", !open);
        });
        header.append(toggle);
        element.classList.add("sm-collapsed");
      } else {
        header.textContent = label;
        if (title) {
          const small = document.createElement("span");
          small.className = "sm-internal";
          small.textContent = title;
          header.append(" ", small);
        }
      }
      element.append(header);
      for (const instruction of instructions) element.append(row(instruction));
      this.list.append(element);
    };
    const kinds = [...new Set(sm.declarations.map((i) => i.text.slice(0, i.text.indexOf(" "))))];
    if (sm.declarations.length > 0) {
      const n = sm.declarations.length;
      group(`${n} declaration${n === 1 ? "" : "s"} (${kinds.join(", ")})`, null, sm.declarations, true);
    }
    for (const f of sm.functions) {
      const label = f.name === "_main" ? "_main (the top level)" : f.source;
      group(label, f.source === f.name || f.name === "_main" ? null : f.name, f.instructions, false);
    }
  }

  // Sets or clears the breakpoint at the instruction (a step), as a click in its gutter does
  toggleBreakpoint(index) {
    const row = this.byIndex.get(index);
    if (!row || row.classList.contains("sm-nostep")) return;
    if (this.breakpoints.has(index)) this.breakpoints.delete(index);
    else this.breakpoints.add(index);
    row.classList.toggle("sm-breakpoint", this.breakpoints.has(index));
    this.onBreakpoints(this.breakpoints);
  }

  // Marks the instruction of the step shown by the debugger (null: none), and scrolls to it
  setCurrent(index) {
    if (this.current) this.current.classList.remove("sm-current");
    this.current = index === null || index === undefined ? null : this.byIndex.get(index) || null;
    if (!this.current) return;
    this.current.classList.add("sm-current");
    if (!this.current.closest(".sm-collapsed")) reveal(this.list, this.current, true);
  }

  // Marks the instruction of a frame of the call stack selected in the debugger (null: none)
  setFrame(index) {
    for (const r of this.list.querySelectorAll(".sm-frame")) r.classList.remove("sm-frame");
    const row = index === null || index === undefined ? null : this.byIndex.get(index);
    if (row) {
      row.classList.add("sm-frame");
      reveal(this.list, row, true);
    }
  }

  // the rows that are shown (not in the collapsed declarations)
  visibleRows() {
    return this.rows.filter((row) => !row.closest(".sm-collapsed"));
  }

  // Whether the code is that of the program in the editor: only then are its spans those of the
  // source in the editor, and linked to it
  setActive(active) {
    this.active = active;
    this.list.classList.toggle("sm-stale", !active);
    if (!active) {
      this.hover(null);
      this.link(null);
      this.onSelect(null);
    } else if (this.selected) this.onSelect(this.rangeOf(this.selected));
  }

  rangeOf(row) {
    return row && row.dataset.span ? this.spans.get(row.dataset.span) : null;
  }

  hover(row) {
    for (const r of this.list.querySelectorAll(".sm-hover")) r.classList.remove("sm-hover");
    if (row && this.active) row.classList.add("sm-hover");
    this.onHover(this.active ? this.rangeOf(row) : null);
  }

  select(row) {
    if (this.selected) {
      this.selected.classList.remove("sm-selected");
      this.selected.setAttribute("aria-selected", "false");
    }
    this.selected = row;
    if (!row) {
      this.list.removeAttribute("aria-activedescendant");
      this.onSelect(null);
      return;
    }
    row.classList.add("sm-selected");
    row.setAttribute("aria-selected", "true");
    this.list.setAttribute("aria-activedescendant", row.id);
    reveal(this.list, row);
    this.onSelect(this.active ? this.rangeOf(row) : null);
  }

  key(event) {
    const rows = this.visibleRows();
    if (rows.length === 0) return;
    const at = rows.indexOf(this.selected);
    const page = Math.max(1, Math.floor(this.list.clientHeight / (rows[0].offsetHeight || 20)) - 1);
    const to = {
      ArrowDown: Math.min(rows.length - 1, at + 1),
      ArrowUp: Math.max(0, at < 0 ? 0 : at - 1),
      PageDown: Math.min(rows.length - 1, at + page),
      PageUp: Math.max(0, at - page),
      Home: 0,
      End: rows.length - 1,
    }[event.key];
    if (to === undefined) {
      if (event.key === "Escape" && this.selected) this.select(null);
      return;
    }
    event.preventDefault();
    this.select(rows[to]);
  }

  // Links the instructions of the innermost expression around the position of the editor (or of
  // none, null): those whose span is that expression, and, less marked, those of the expressions
  // in it. Returns the range of the expression, or null
  linkAt(position) {
    const found = position && this.active ? innermost(this.spans, position) : null;
    this.link(found);
    return found ? found.range : null;
  }

  link(found) {
    for (const row of this.linked) row.classList.remove("sm-linked", "sm-linked-inner");
    this.linked = [];
    if (!found) return;
    let first = null;
    for (const row of this.rows) {
      const range = this.rangeOf(row);
      if (!range) continue;
      if (row.dataset.span === found.key) {
        row.classList.add("sm-linked");
        first = first || row;
      } else if (containsRange(found.range, range)) row.classList.add("sm-linked-inner");
      else continue;
      this.linked.push(row);
    }
    if (first && !first.closest(".sm-collapsed")) reveal(this.list, first);
  }
}
