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

When a `.bc` path is used, its directory is added as the first unit search path.
When a unit name is used, the VM searches only the paths passed with `-I`.
The `-I` paths are searched in the order of the options; the first path that has a unit is taken.

You can also add directories to the list of searched paths for imported modules:

```bash
./lama.exe -I lib/ -I stdlib/ Main
```

`lamac` searches the paths given with its `-I` before its runtime directory, which holds the
standard library: give the directory of the standard library last, as here, for the VM to take
the units in the same order (a unit of the program may have the name of one of the standard
library).

Program arguments are passed after the unit name or `.bc` path:

```bash
./lama.exe -I stdlib/ Main arg1 arg2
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
