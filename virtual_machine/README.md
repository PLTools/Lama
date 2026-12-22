# ![Lama](../lama.svg) virtual machine

This directory contains the implementation of the virtual machine for the ![Lama](../lama.svg) programming language.

Documentation is split as follows:

* [`SPEC.md`](SPEC.md) - bytecode file format and instruction reference.
* [`README.md`](README.md) - implementation overview, build instructions, and command-line usage.

## Build

```bash
# Release
make

# Debug
make debug

# Remove build artifacts
make clean
```

`make` builds `lama.exe` here, with the objects in `.vm-build/`; `dune build` builds it as well,
and the installation names it `lamavm`. The objects are rebuilt when a header that they include changes, or
the compiler or its flags: `make` after `make debug` builds the release VM again.

The debug build prints every instruction that runs on stderr, and is compiled without optimisation
and with AddressSanitizer. The handler of an instruction calls the handler of the next one, and the
call has to be compiled into a jump, or the C stack grows with every instruction. With `musttail`
(GCC 15 and later, clang 13 and later) it is one at every optimisation level; with an older
compiler, a build without optimisation (`-O0`) dispatches from a loop instead, and so does a build
with `-DVM_LOOP_DISPATCH`, which GCC before 15 needs at `-O1` and `-Og` (see `ops.h`).

## Usage

The units of a program are compiled with `lamac -b`, one by one, each after the units it imports:
`lamac -b` writes the bytecode file of a unit (`.bc`) and its interface (`.i`, the same as
`lamac -c` writes), against which the units that import it are compiled.

The input can be a path to the main `.bc` file:

```bash
./lama.exe Main.bc
```

or a unit name:

```bash
./lama.exe Main
```

A path names exactly that file: if it does not exist, that is an error (`Error: Main.bc: No such
file or directory`), even if a unit `Main` is in the search path. The VM looks for a unit `U` given
by its name, and for the units that the program imports, as the file `U.bc` in its search path, and
takes the first directory that has it:

1. the directory of the `.bc` file, when a path is given rather than a unit name;
2. the directories given with `-I`, in the order of the options:

   ```bash
   ./lama.exe -I lib/ -I other/ Main
   ```

3. the standard library: `$LAMA/x64` if the environment variable `LAMA` is set, otherwise
   `<prefix>/share/Lama/x64` for the VM `<prefix>/bin/lamavm` (`$(opam var share)/Lama/x64` in an
   opam switch), if `<prefix>/share/Lama` exists.

The VM finds its installation from its own executable, with the symbolic links to it resolved, as
`lamac` finds its runtime directory: an installed VM runs a program that imports units of the
standard library without `-I` or `LAMA`, also when the installation has been moved, or through a
symbolic link. The standard library comes last, as in `lamac`, which searches the paths given with
its `-I` before its runtime directory: a unit of the program may have the name of one of the
standard library. The VM of the source tree is not installed: give it the standard library with
`-I stdlib/x64` (built by `dune build`), or with `LAMA=$PWD/stdlib`.

A unit that is in none of these directories is an error, which names them, with exit code 1, as
is a circular import (`Error: B.bc: circular import of unit 'A'`):

```
Error: Main.bc: could not find a bytecode file for import 'List' in ".", "lib"
```

Program arguments are passed after the unit name or `.bc` path:

```bash
./lama.exe -I lib/ Main arg1 arg2
./lama.exe Main.bc arg1 arg2
```

The options of the VM come before the unit: everything after it is passed to the program, also the
arguments that start with `-` (`./lama.exe Main.bc -d` runs `Main` with the argument `-d`). `--`
ends the options too.

The stack of the VM is 3 times the limit of the stack of the process (`ulimit -s`; 4 GiB if there
is no limit): a program recurses at least as deep as when it is compiled to x86-64 code, except
through tail calls, which x86-64 code turns into jumps. A deeper recursion fails with
`*** FAILURE: stack overflow` and exit code 255.

The VM checks every unit when it loads it, and links the units: a malformed file, an undefined
function or global variable, or a public symbol defined twice (or defined by the runtime too) is an
error, reported as `Error: <file>: ...`, with exit code 1 (see [Loading](SPEC.md#loading)).

To print bytecode metadata and instructions without executing the program:

```bash
./lama.exe --disassemble Main.bc
```

Run `./lama.exe --help` for the full list of command-line options.

## Architecture

![VM Architecture](arch.svg)

The figure shows the main components of the virtual machine and the relationships between them. The command-line interface (CLI) is the external entry point: it receives the parameters and passes control to the virtual machine facade. The facade coordinates the remaining components: it loads bytecode files, decodes and links them and prepares its garbage collector.

The virtual machine follows a stack-based architecture where operands are pushed onto the operand stack, and operations consume these operands and push their results back onto it.
