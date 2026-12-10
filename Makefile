.PHONY: all regression
.PHONY: clean test regression regression-expressions regression-all uninstall install build

INSTALL ?= install -v
MKDIR ?= mkdir
BUILDDIR = _build

# the prefix of the installation, as in make install PREFIX=/usr/local: lamac goes into
# $(PREFIX)/bin, the runtimes and the standard library into $(PREFIX)/share/Lama. By default it is
# the one that dune chooses, that of the current opam switch
PREFIX ?=
PREFIX_OPTION = $(if $(PREFIX),--prefix $(abspath $(PREFIX)))

.DEFAULT_GOAL := build

all: build test

build:
	dune b src runtime runtime32 stdlib tutorial virtual_machine

install: all
	dune b @install --profile=release
	dune    install --profile=release $(PREFIX_OPTION)

# removes what make install has installed, with the same PREFIX; dune uninstall takes the list of
# the files from the build, and needs it built
uninstall:
	dune b @install --profile=release
	dune uninstall $(PREFIX_OPTION)

regression-all: regression regression-expressions

test: regression
regression:
	dune test regression stdlib/regression spec/examples

regression-expressions:
	dune test regression_long

clean:
	@dune clean

