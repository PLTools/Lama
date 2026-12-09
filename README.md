| Lama         1.3    |
|---------------------|
| [![Lama 1.3][1]][2] |

[1]:  https://github.com/PLTools/Lama/actions/workflows/ci.yml/badge.svg?branch=1.30
[2]:  https://github.com/PLTools/Lama/actions/workflows/ci.yml?query=branch%3A1.30

# Lama

![lama](lama.svg) is a programming language (initially developed by JetBrains Research) for educational purposes as an exemplary language to introduce the domain of programming languages, compilers, and tools.
Its general characteristics are:

* procedural with first-class functions - functions can be passed as arguments, placed in data structures,
  returned and "constructed" at runtime via closure mechanism;
* with lexical static scoping;
* strict - all arguments of function application are evaluated before a function body;
* imperative - variables can be re-assigned, function calls can have side effects;
* untyped - no static type checking is performed;
* with S-expressions and pattern-matching;
* with user-defined infix operators, including those defined in local scopes;
* with automatic memory management (garbage collection).

The name ![lama](lama.svg) is an acronym for *Lambda-Algol* since the language has borrowed the syntactic shape of operators from **Algol-68**; [**Haskell**](http://www.haskell.org) and [**OCaml**](http://ocaml.org) can be mentioned as other languages of inspiration.

The main purpose of ![lama](lama.svg) is to present a repertoire of constructs with certain runtime behavior and relevant implementation techniques.
The lack of a type system (a vital feature for a real-world language
for software engineering) is an intensional decision that allows showing the unchained diversity of runtime behaviors, including those that a typical type system is called to prevent.
On the other hand the language can be used in the future as a raw substrate to apply various ways of software verification (including type systems).

The current implementation contains native code compilers for **x86-64** (GNU/Linux and macOS) and for **x86-32** (GNU/Linux only, with either the current runtime library or the legacy one), written in **OCaml**, a runtime library with garbage-collection support and a bytecode virtual machine written in **C**, and a small standard library, written in ![lama](lama.svg) itself.

In addition, a source-level reference interpreter is implemented as well as a compiler to a small abstract stack machine.
This abstract stack machine code can in turn be serialized as bytecode for execution by the virtual machine, or used as an intermediate representation by the native code compiler.

## Language Specification

The language specification is published [as a web page](https://pltools.github.io/Lama/) and
[as a PDF](https://pltools.github.io/Lama/lama-spec.pdf), built from its LaTeX sources in [spec](spec)
on the branch `1.30`. To build it locally, run `make -C spec` for the PDF or `make -C spec html` for the
web page (see [spec/html](spec/html/README.md)).

Next to it, [the sandbox](https://pltools.github.io/Lama/sandbox/) runs Lama programs in the browser
with the interpreters of the compiler, compiled to JavaScript (see [sandbox](sandbox/README.md)).

## Installation

Supported systems: GNU/Linux on x86-64, and macOS on x86-64 (on Apple silicon, through Rosetta).
The x86-32 targets (`-32`, `-m32-legacy`) and the virtual machine are built on Linux only.

***Windows*** users should use the Windows Subsystem for Linux (WSL), with Ubuntu.

* Prerequisites:

  - Linux: `gcc`

    For example, on Debian or Ubuntu:
    ```bash
    sudo apt install gcc
    ```

  - macOS: `clang`

    It comes with the developer tools.

  - [opam](http://opam.ocaml.org) 2.1 or newer, which also offers to install the system packages that
    Lama needs (`libffi`, and on Ubuntu `gcc-multilib` for the x86-32 targets) with the package
    manager of the system
  - [OCaml](http://ocaml.org) 4.14 (the tests run with 4.14.2), which opam installs (see below).
    A compiler with `flambda` is recommended.

* Check that `opam` is installed (using commands `which opam` or `opam --version`)

**Installation guide**

1. Install the right [switch](https://opam.ocaml.org/doc/Manual.html#Switches) for the OCaml compiler

    ```bash
    opam switch create lama --packages=ocaml-variants.4.14.2+options,ocaml-option-flambda
    ```

    * In the above command:

      - `opam switch create` is a subcommand to create a new switch
      - `ocaml-variants.4.14.2+options` is the name of a standard template for the switch, and
        `ocaml-option-flambda` turns `flambda` on
      - `lama` is an alias for the switch being created; on success a directory `$(HOME)/.opam/lama` should be created

2. Update PATH variable for the fresh switch. (You can add this command to your `~/.bashrc` for convenience)
    ```bash
    eval $(opam env --switch=lama --set-switch)
    ```

     * Check that the OCaml compiler is now available in PATH by running `which ocamlc`; it should answer with `/home/user/.opam/lama/bin/ocamlc` (or similar) and `ocamlc -v` should answer with
    ```
    The OCaml compiler, version 4.14.2
    Standard library directory: /home/user/.opam/lama/lib/ocaml
    ```

3. Pin Lama package using `opam` and right URL

    ```bash
    opam pin add Lama https://github.com/PLTools/Lama.git\#1.30 --no-action
    ```

    The `#` is escaped because in various shells it starts a comment

4. Install the system packages and the OCaml libraries that Lama needs, and Lama itself

    ```bash
    opam install Lama --yes
    ```

    opam asks before it runs the package manager of the system (for example, `sudo apt-get install
    gcc-multilib libffi-dev`).

    Until the parser library ostap releases the changes that make Lama parse faster, opam pins
    `ostap` in the switch to a fork that has them (`pin-depends` in `Lama.opam`), and installs that
    fork in place of any other ostap.

    To install Lama from a clone of the repository or from a source archive instead, run
    `opam install .` in its directory.

5. Check that `lamac` executable was installed: `which lamac` should answer with

    ```
    /home/<USER>/.opam/lama/bin/lamac
    ```

    and `lamac -v` prints the version. The installation contains the compiler `lamac` and the
    virtual machine `lamavm` (Linux only) in `bin`, and the runtime and the standard library of
    each target in `share/Lama` (in `x64`, `x32` and `x32-legacy`), here
    `$(opam var share)/Lama`. `lamac` and `lamavm` find them next to their own `bin` directory, so
    an installation can be moved, and they can be run through a symbolic link; the environment
    variable `LAMA` (or the option `-runtime` of `lamac`) names another place.

### The first program

```bash
cat > hello.lama <<'END'
import List;

fun fact (n) {
  if n <= 1 then 1 else n * fact (n - 1) fi
}

printf ("Hello, world!\n");
printf ("Factorials: %s\n", string (map (fact, {1, 2, 3, 4, 5})))
END
lamac hello.lama
./hello
```

prints

```
Hello, world!
Factorials: {1, 2, 6, 24, 120}
```

`lamac -32 hello.lama` builds an x86-32 executable instead (Linux only). `lamac -b hello.lama`
compiles the program to bytecode, `hello.bc`, which the virtual machine runs:

```bash
lamac -b hello.lama
lamavm hello.bc
```

The virtual machine finds the units of the standard library as `lamac` does, in `share/Lama/x64`
of its installation (or in `$LAMA/x64`), after the directories given with `-I`.

`lamac -i` interprets the program and `lamac -s` its stack machine code. The interpreters have only
a few builtins (`read`, `write`, `length`, `string` and `compare`), and no imports:

```bash
cat > fact.lama <<'END'
fun fact (n) {
  if n <= 1 then 1 else n * fact (n - 1) fi
}

write (fact (10))
END
lamac -i fact.lama
```

The [specification](https://pltools.github.io/Lama/) describes all the options in the chapter
"Driver Options and Separate Compilation".

### Building from source

```bash
git clone https://github.com/PLTools/Lama.git --branch 1.30
cd Lama
opam install . --deps-only
dune build
```

`opam install . --deps-only` installs what Lama needs, as step 4 does. `dune build` builds the
compiler (`_build/default/src/Driver.exe`), the runtime and the standard library (in
`_build/default/`), the virtual machine (`virtual_machine/lama.exe`, on Linux) and the tutorial. The
compiler of the build is not installed, so it is given its runtime directory with `-runtime` (or
`LAMA`):

```bash
B=$PWD/_build/default
$B/src/Driver.exe -runtime $B/runtime -I $B/stdlib/x64 hello.lama
```

`dune test` runs the tests. `make install` builds Lama, runs the tests and installs the build into
the current opam switch, as `opam install .` does; `make install PREFIX=<dir>` installs it into
`<dir>` instead, with `lamac` in `<dir>/bin` and the runtimes and the standard library in
`<dir>/share/Lama` (`dune install` and `dune install --prefix <dir>` install without the tests).
`make uninstall`, with the same `PREFIX`, removes what was installed, and `make clean` (or
`dune clean`) removes everything that the build has made in the clone.

### Smoke-testing (optional)

`dune build` builds the programs of the [tutorial](tutorial) too: run `tutorial/Hello.x64.exe`, or
on Linux `tutorial/x32/Hello.x32.exe`, in the clone.

### Useful links

* [Plugin for VS Code](https://marketplace.visualstudio.com/items?itemName=mrartemsav.lama-lsp)

### Changes in Lama 1.3

* Migrated from x86-32 to x86-64 architecture.
* The x86-32 target is still there on GNU/Linux: `lamac -32` links the program with the same runtime
  library built for x86-32, and `lamac -m32-legacy` with the legacy runtime library of the previous
  versions.
* Added `let ... in ...` construct.
* The whole name of a constructor is significant, as in the interpreters: in the compiled code a tag
  was a hash of its first 10 characters (5 on x86-32), and constructors whose names shared them were
  the same constructor.
* Added `-g` mode
* Changed regex syntax ...

### Changes in Lama 1.2

* New garbage collector: single-threaded stop-the-world `LISP2` (see GC Handbook for details: [1st edition](https://www.cs.kent.ac.uk/people/staff/rej/gcbook/), [2nd edition](http://gchandbook.org/)) [mark-compact](https://www.memorymanagement.org/glossary/m.html#term-mark-compact).
