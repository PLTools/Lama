// Builds the page of the sandbox into a directory (by default ../_site):
//   node build.mjs [--out DIR] [--lamac FILE]
// It bundles src/main.js with the editor (Monaco) into main.js and main.css, and the worker of the
// editor into editor.worker.js, with esbuild; and copies the files of the page and the compiler
// compiled to JavaScript, lamac.js (by default ../../_build/default/sandbox/lamac.js, which
// "dune build --profile=release sandbox/lamac.js" makes; see ../Makefile).

import * as esbuild from "esbuild";
import { chmodSync, copyFileSync, existsSync, mkdirSync, rmSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { parseArgs } from "node:util";

const here = dirname(fileURLToPath(import.meta.url));
const { values } = parseArgs({
  options: {
    out: { type: "string", default: join(here, "..", "_site") },
    lamac: { type: "string", default: join(here, "..", "..", "_build", "default", "sandbox", "lamac.js") },
  },
});

// relative to the current directory
values.out = resolve(values.out);
values.lamac = resolve(values.lamac);

if (!existsSync(values.lamac)) {
  console.error(`${values.lamac} does not exist: build it with "dune build --profile=release sandbox/lamac.js"`);
  process.exit(1);
}

rmSync(values.out, { recursive: true, force: true });
mkdirSync(values.out, { recursive: true });

const common = {
  bundle: true,
  minify: true,
  target: ["es2022"],
  legalComments: "linked",
  logLevel: "warning",
  absWorkingDir: here,
};

// the page: an ES module, with the CSS of the editor and its font
await esbuild.build({
  ...common,
  entryPoints: { main: "src/main.js" },
  format: "esm",
  outdir: values.out,
  loader: { ".ttf": "file", ".lama": "text", ".input": "text" },
  assetNames: "[name]-[hash]",
});

// the worker of the editor (a classic worker)
await esbuild.build({
  ...common,
  entryPoints: { "editor.worker": "monaco-editor/editor/editor.worker.js" },
  format: "iife",
  outdir: values.out,
});

for (const file of ["index.html", "sandbox.css", "run-worker.js", "lama.js"]) {
  copyFileSync(join(here, file), join(values.out, file));
}
copyFileSync(values.lamac, join(values.out, "lamac.js"));
chmodSync(join(values.out, "lamac.js"), 0o644);
