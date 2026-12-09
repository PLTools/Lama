# The HTML version of the specification

The LaTeX sources in `spec/` are the only source of the specification. Besides the PDF, they are
converted to a single HTML page by [LaTeXML](https://math.nist.gov/~BMiller/LaTeXML/); formulas
become MathML, which browsers render themselves (no JavaScript, nothing loaded from elsewhere).

    make -C spec html    # spec/_html/index.html (intermediate XML and logs in spec/_latexml/)
    make -C spec site    # the PDF too, copied to spec/_html/lama-spec.pdf
    make -C spec         # the PDF only, as before

LaTeXML 0.8.8 or later is needed (`apt install latexml` on Debian or Ubuntu); the PDF needs TeX
Live with the packages that `.github/workflows/spec.yml` installs. That workflow builds both on
pull requests that change `spec/` and publishes them on <https://pltools.github.io/Lama/> from 1.30.

The last lines of the logs, which `make html` prints, should report no errors; the workflow turns
an error into a warning of the run.

## Files

- `lama-html.ltxml` — LaTeXML bindings, loaded with `--preload`. They do not change the PDF:
  - listings: the style of a comment delimiter (`morecomment=[l][\ttfamily]{--}`) is applied, and
    `escapechar` does not apply in `\lstinline`, as in listings.sty; `\lstinline` in a formula is
    a box of text, as in TeX;
  - the items of the grammars (`\term`, `\nonterm`, `\token`, `\defterm`) are separate atoms of
    the formula, so that each keeps its style;
  - the examples saved in an `lrbox` are blocks;
  - `\lamaexample` (an example program of `../examples/`, below) is a listing like those of the
    environment `lstlisting`, with an attribute naming its program;
  - `\lama` is text, the page has a title and a link to the PDF;
  - every `\descr` entry is an item of a definition list with a stable anchor;
  - the cross-references of `../lama-xrefs.tex` (below) are made without the `.aux` file of the
    PDF.
- `lama-html.css` — the style of the page, on top of that of LaTeXML.

`latexml` runs with `--nocomments`: the comments of the sources, and the line numbers which it
adds as comments every 25 lines, are not in the page, but as comments of the XML they change it
where they fall (one between a formula and the caption of a figure adds a line break).

## Examples

The example programs of the specification are complete programs in `spec/examples/`, which the
tests there run in every mode of the compiler (see `spec/examples/gen.ml`). The specification shows
them with `\lamaexample[options]{name}`, `examples/<name>.lama` as a listing, whole or the lines that
the options of listings select (`linerange=3-5`), so the text shown is that of the program tested.

In the HTML page such a listing has the attribute `data-lama-example="examples/<name>.lama"`, and
`make html` copies the programs, with their inputs (`<name>.input`) and expected outputs
(`<name>.expected`), to `_html/examples/`, so that a script of the page can load and run them.

## Cross-references and the index

`spec/lama-xrefs.tex` defines them for the PDF; the binding does the same in the HTML version.

- `\defterm{x}` is the left-hand side of the production of a non-terminal, the target `#nt-x`;
  `\nonterm{x}` is a use of it, a link to the production. `\nontermstyle{x}` has the style alone.
- `\stdref{\lstinline|printf|}` is a mention of a name of the standard library, a link to its
  entry: to the function or variable of that name, to the infix operator, or, for a name with a
  capital letter, to the unit (the section labelled `sec:std:<unit>` or `sec:<unit>`).
- A non-terminal or a name without a target is a warning of the build (in the log of LaTeX:
  "Non-terminal `x' undefined", "Library name `x' undefined"), and its text is not a link.
- `\index{...}` entries make the index: `makeindex` for the PDF, `latexmlpost` for the HTML page.

The links keep the font and the colour of the text: in the PDF they have no border, in the HTML
page a faint dotted underline. The anchor of a non-terminal is also a named destination of the PDF
(`lama-spec.pdf#nt-scopeExpression`).

## Anchors

Sections and figures with a `\label` have it as their anchor: `#sec:stdlib`, `#sec:std`,
`#case_expression`. The production of a non-terminal is `#nt-` and its name: `#nt-scopeExpression`.
An entry of the standard library has an anchor made of its kind and name:

| entry                        | anchor                   |
|------------------------------|--------------------------|
| `fun printf (fmt, ...)`      | `#fun-printf`            |
| `infix ++ at + (str1, str2)` | `#infix-plus-plus`       |
| `sysargs`                    | `#var-sysargs`           |

The characters of an operator are spelled out (`+` plus, `-` minus, `*` star, `/` slash,
`%` percent, `$` dollar, `#` hash, `@` at, `!` bang, `|` bar, `&` amp, `^` caret, `~` tilde,
`?` question, `<` lt, `>` gt, `:` colon, `=` eq, `\` backslash, `.` dot), so `<+>` is
`#infix-lt-plus-gt`. A name described more than once gets the title of its (sub)section as well:
`#fun-compareOf-maps`, `#fun-compareOf-sets`, `#fun-compareOf-hash-tables`. Each entry has a `¶`
link to itself. These anchors are also the named destinations of the PDF
(`lama-spec.pdf#fun-printf`) and labels of LaTeX.
