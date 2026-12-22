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
  - `\lama` is text, the page has a title and a link to the PDF;
  - every `\descr` entry is an item of a definition list with a stable anchor.
- `lama-html.css` — the style of the page, on top of that of LaTeXML.

## Anchors

Sections and figures with a `\label` have it as their anchor: `#sec:stdlib`, `#sec:std`,
`#case_expression`. An entry of the standard library has an anchor made of its kind and name:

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
link to itself.
