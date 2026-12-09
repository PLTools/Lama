# The runtimes and the standard library of Lama

This directory, `<prefix>/share/Lama`, is a part of an installation of Lama (`dune install`,
`opam install` or `make install`). For each target of the compiler it has the runtime library
(`runtime.a`), the interface of the runtime (`Std.i`) and the units of the standard library (their
sources, interfaces and object files):

- `x64`: x86-64, the default target (`lamac`, `lamac -64`), with the bytecode of the units for the
  virtual machine as well;
- `x32`: x86-32 (`lamac -32`, Linux only);
- `x32-legacy`: x86-32 with the legacy runtime (`lamac -m32-legacy`, Linux only).

The compiler `<prefix>/bin/lamac` and the virtual machine `<prefix>/bin/lamavm` find this directory
from their own location, so the installation can be moved. Another compiler can be given it with the
environment variable `LAMA=<prefix>/share/Lama`, or the directory of one target with
`-runtime <prefix>/share/Lama/x64`; another virtual machine with `LAMA` too, or with
`-I <prefix>/share/Lama/x64`.
