// Runs Lama programs with the compiler compiled to JavaScript (lamac.js, through lama.js, as the page
// runs them) and with the native driver (Driver.exe), in both interpreters (-i and -s), and checks
// that their standard output, standard error and exit code are the same.
//
//   node compare.js --lamac FILE --lama FILE --driver FILE --runtime DIR --stdlib DIR [--jobs N] [--all]
//                   FILE.lama...
//
// A program FILE.lama is run with FILE.input as its input if there is one, as "program.lama" (the
// name that lama.run gives it): Driver.exe -runtime DIR -I STDLIB -i program.lama < FILE.input, in a
// directory of its own, where STDLIB is the directory of the interfaces of the standard library
// (stdlib/x64 of the build), which the sandbox has next to Std.i, as an installed compiler has them.
// Besides the programs given, a program imports every unit of the standard library (UNIT.i in
// STDLIB), and another one all of them at once. A program listed in DIFFERENT gives another output
// in the sandbox, for the reason given there; the test fails if it gives the same one. The programs
// listed in SLOW are skipped, unless --all is given.

"use strict";

const { spawnSync } = require("node:child_process");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { parseArgs } = require("node:util");
const { Worker, isMainThread, parentPort, workerData } = require("node:worker_threads");

// The programs whose output in the sandbox differs from that of the native interpreters: the
// integers of js_of_ocaml have 32 bits, those of OCaml on a 64-bit machine 63
const DIFFERENT = {
  test115: "integer constants of more than 32 bits",
  test135: "integers of more than 32 bits in the input",
};

// The programs that take seconds in the native interpreters, and minutes in JavaScript
const SLOW = {
  test074: "16 s in the native interpreter of the source, 5 min in JavaScript",
  test084: "4-5 s in the native interpreters, 2 min in JavaScript",
};

const MODES = ["i", "s"];

function runNative(options, source, input, mode) {
  const dir = fs.mkdtempSync(path.join(options.tmp, "run-"));
  try {
    fs.writeFileSync(path.join(dir, "program.lama"), source);
    const args = ["-runtime", options.runtime, "-I", options.stdlib, "-" + mode, "program.lama"];
    const r = spawnSync(options.driver, args, {
      cwd: dir,
      input,
      encoding: "utf8",
      timeout: 120000,
    });
    if (r.error) throw r.error;
    return { stdout: r.stdout, stderr: r.stderr, exitCode: r.status };
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
}

// The programs that import the units of the standard library, whose interfaces are in the directory
// dir: every unit alone, and all of them at once. The sandbox must have the interface of every unit
// that the build of the standard library makes (../dune lists them)
function importPrograms(dir) {
  const units = fs
    .readdirSync(dir)
    .filter((file) => file.endsWith(".i"))
    .map((file) => file.slice(0, -".i".length))
    .sort();
  if (units.length === 0) throw new Error(`compare.js: no interface of a unit in ${dir}`);
  const program = (name, file, imports) => ({
    name,
    file: path.relative(process.cwd(), path.join(dir, file)),
    source: `import ${imports};\nwrite (1)\n`,
    input: "",
  });
  return [
    ...units.map((unit) => program(`import-${unit}`, unit + ".i", unit)),
    program("import-all", "*.i", units.join(", ")),
  ];
}

if (isMainThread) {
  const { values, positionals } = parseArgs({
    allowPositionals: true,
    options: {
      lamac: { type: "string" },
      lama: { type: "string" },
      driver: { type: "string" },
      runtime: { type: "string" },
      stdlib: { type: "string" },
      jobs: { type: "string", default: String(Math.min(4, os.availableParallelism())) },
      all: { type: "boolean", default: false },
    },
  });
  for (const option of ["lamac", "lama", "driver", "runtime", "stdlib"]) {
    if (!values[option]) {
      console.error(`compare.js: --${option} expected`);
      process.exit(2);
    }
    values[option] = path.resolve(values[option]);
  }
  values.tmp = fs.mkdtempSync(path.join(os.tmpdir(), "lama-sandbox-"));

  const programs = [];
  for (const file of positionals) {
    const name = path.basename(file, ".lama");
    if (SLOW[name] && !values.all) {
      console.log(`skipped (${SLOW[name]}): ${file}`);
      continue;
    }
    const inputFile = file.replace(/\.lama$/, ".input");
    const input = fs.existsSync(inputFile) ? fs.readFileSync(inputFile, "utf8") : "";
    programs.push({ name, file, source: fs.readFileSync(file, "utf8"), input });
  }
  programs.push(...importPrograms(values.stdlib));
  const jobs = programs.flatMap((program) => MODES.map((mode) => ({ ...program, mode })));

  const results = [];
  let next = 0;
  const start = Date.now();
  const workers = Array.from({ length: Math.max(1, Math.min(+values.jobs, jobs.length)) }, () =>
    new Promise((resolve, reject) => {
      const worker = new Worker(__filename, { workerData: values });
      const give = () => {
        if (next < jobs.length) worker.postMessage(jobs[next++]);
        else worker.terminate().then(resolve);
      };
      worker.on("message", (result) => {
        results.push(result);
        give();
      });
      worker.on("error", reject);
      give();
    }),
  );

  Promise.all(workers).then(() => {
    fs.rmSync(values.tmp, { recursive: true, force: true });
    let failures = 0;
    results.sort((a, b) => (a.name + a.mode).localeCompare(b.name + b.mode));
    for (const r of results) {
      const reason = DIFFERENT[r.name];
      const same = ["stdout", "stderr", "exitCode"].every((k) => r.native[k] === r.js[k]);
      if (same && !reason) continue;
      if (!same && reason) {
        console.log(`different, as expected (${reason}): ${r.file} -${r.mode}`);
        continue;
      }
      failures++;
      if (same) {
        console.log(`FAIL ${r.file} -${r.mode}: the same output, but listed as different (${reason})`);
        continue;
      }
      console.log(`FAIL ${r.file} -${r.mode}:`);
      for (const k of ["stdout", "stderr", "exitCode"]) {
        if (r.native[k] !== r.js[k]) {
          console.log(`  ${k}, native:     ${JSON.stringify(r.native[k])}`);
          console.log(`  ${k}, JavaScript: ${JSON.stringify(r.js[k])}`);
        }
      }
    }
    const slowest = [...results].sort((a, b) => b.time - a.time).slice(0, 5);
    console.log("slowest in JavaScript: " + slowest.map((r) => `${r.name} -${r.mode} ${(r.time / 1000).toFixed(1)} s`).join(", "));
    const programs = new Set(results.map((r) => r.file)).size;
    console.log(
      `${programs} programs, ${results.length} runs: ${results.length - failures} as expected, ${failures} failed ` +
        `(${((Date.now() - start) / 1000).toFixed(1)} s)`,
    );
    process.exit(failures === 0 ? 0 : 1);
  });
} else {
  const lama = require(workerData.lama)(require(workerData.lamac));
  parentPort.on("message", (job) => {
    const native = runNative(workerData, job.source, job.input, job.mode);
    const t0 = performance.now();
    const r = lama.run(job.source, job.input, job.mode);
    const js = { stdout: r.stdout, stderr: r.stderr, exitCode: r.exitCode };
    parentPort.postMessage({ name: job.name, file: job.file, mode: job.mode, native, js, time: performance.now() - t0 });
  });
}
