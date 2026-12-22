# The sandbox: the compiler compiled to JavaScript, and its web page (see README.md).
#
#   make          builds the page into _site/: needs js_of_ocaml (>= 6.5) and Node.js with npm
#   make test     compares the sandbox with the native interpreters (Node.js)
#   make serve    serves _site/ on http://localhost:8000/
#
# SITE=DIR puts the page into DIR instead of _site/ (the workflow of the specification puts it
# into spec/_html/sandbox/). The compiler is built with dune in the release profile, in
# $(DUNE_BUILD_DIR) if it is set (an absolute path), as dune does.

DUNE   ?= dune
NPM    ?= npm
NODE   ?= node
PYTHON ?= python3
SITE   ?= _site
PORT   ?= 8000

BUILD_DIR := $(or $(DUNE_BUILD_DIR),../_build)
LAMAC     := $(BUILD_DIR)/default/sandbox/lamac.js

all: web/node_modules/.package-lock.json
	$(DUNE) build --root .. --profile=release ./sandbox/lamac.js
	$(NODE) web/build.mjs --out $(SITE) --lamac $(LAMAC)

# the editor and esbuild, as package-lock.json pins them
web/node_modules/.package-lock.json: web/package.json web/package-lock.json
	cd web && $(NPM) ci --ignore-scripts --no-audit --no-fund

test:
	$(DUNE) build --root .. --profile=release @sandbox/runtest

serve:
	$(PYTHON) -m http.server --directory $(SITE) --bind 127.0.0.1 $(PORT)

clean:
	rm -rf _site web/node_modules

.PHONY: all test serve clean
