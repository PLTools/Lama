// Runs Lama programs with the compiler compiled to JavaScript (lamac.js, through lama.js, as the page
// runs them) and with the native driver (Driver.exe), in both interpreters (-i and -s), and checks
// that their standard output, standard error and exit code are the same. It also compiles each
// program into the stack machine code with spans, as the page shows it (lama.sm), and checks that
// the code is the dump of the native driver (lamac -s -dsl, program.sml), with its warnings, or that
// both give the same error. And it runs each program with the debugger of the page (lama.debug, in
// both interpreters: modes "di" and "ds"), and checks that it runs as the native interpreter does:
// the output of its last step, its failure (or error) and its exit code are those of the native run,
// and a run again to the last step is the same run (the debugger checks its steps); a program that
// runs longer than the limit of the debugger (lama.DEBUG_LIMIT steps) must write the start of the
// native output.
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

// The programs whose output in the sandbox differs from that of the native interpreters, and in
// which modes: the integers of js_of_ocaml have 32 bits, those of OCaml on a 64-bit machine 63
const DIFFERENT = {
  test115: { reason: "integer constants of more than 32 bits", modes: ["i", "s", "sm", "di", "ds"] },
  test135: { reason: "integers of more than 32 bits in the input", modes: ["i", "s", "di", "ds"] },
};

// The programs that take seconds in the native interpreters, and minutes in JavaScript
const SLOW = {
  test074: "16 s in the native interpreter of the source, 5 min in JavaScript",
  test084: "4-5 s in the native interpreters, 2 min in JavaScript",
};

// the runs of the interpreters, the stack machine code ("sm"), and the runs of the debugger ("di",
// "ds", compared with the runs of -i and -s)
const MODES = ["i", "s", "sm", "di", "ds"];

// mode "sm": lamac -s -dsl, and the dump it writes (null if it writes none); "di", "ds": -i, -s
function runNative(options, source, input, mode) {
  const dir = fs.mkdtempSync(path.join(options.tmp, "run-"));
  try {
    fs.writeFileSync(path.join(dir, "program.lama"), source);
    const flags = mode === "sm" ? ["-s", "-dsl"] : ["-" + mode.slice(-1)];
    const args = ["-runtime", options.runtime, "-I", options.stdlib, ...flags, "program.lama"];
    const r = spawnSync(options.driver, args, {
      cwd: dir,
      input,
      encoding: "utf8",
      timeout: 120000,
    });
    if (r.error) throw r.error;
    const result = { stdout: r.stdout, stderr: r.stderr, exitCode: r.status };
    if (mode === "sm") {
      const dump = path.join(dir, "program.sml");
      result.sml = fs.existsSync(dump) ? fs.readFileSync(dump, "utf8") : null;
    }
    return result;
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
}

// The code that lama.sm gives, as lamac -dsl dumps it: its instructions in the order of their
// numbers, each with its span after a tab. problems: what is wrong with the groups of the code
function smText(sm) {
  const problems = [];
  const all = [];
  for (const i of sm.declarations) {
    if (!/^(IMPORT|PUBLIC|EXTERN) /.test(i.text)) problems.push(`not a declaration: ${i.text}`);
    all.push(i);
  }
  for (const f of sm.functions) {
    const [label, begin] = f.instructions;
    if (!label || label.text !== `LABEL (${JSON.stringify(f.name)})` || !begin || !begin.text.startsWith(`BEGIN (${JSON.stringify(f.name)}, `)) {
      problems.push(`function ${f.name} does not start with its label and BEGIN`);
    }
    f.instructions.forEach((i, k) => {
      if (k > 0 && i.index !== f.instructions[k - 1].index + 1) problems.push(`function ${f.name}: instruction ${i.index} after ${f.instructions[k - 1].index}`);
    });
    all.push(...f.instructions);
  }
  all.sort((a, b) => a.index - b.index);
  all.forEach((i, k) => {
    if (i.index !== k) problems.push(`instruction ${k} is numbered ${i.index}`);
  });
  const text = all.map((i) => i.text + (i.span ? `\t${i.span[0]}:${i.span[1]}-${i.span[2]}:${i.span[3]}` : "") + "\n").join("");
  return { text, problems };
}

// Whether the code of the sandbox (js, from lama.sm) is that of the native driver: the dump of
// lamac -s -dsl and its warnings (the standard error before the program runs), or the same error.
// The differences, if any
function compareSm(native, js) {
  const differences = [];
  if (native.sml === null) {
    if (js.sm !== null) differences.push("the native driver writes no code, the sandbox gives some");
    if (js.stderr !== native.stderr) differences.push(`stderr, native: ${JSON.stringify(native.stderr)}\n  stderr, JavaScript: ${JSON.stringify(js.stderr)}`);
    if (js.exitCode !== native.exitCode) differences.push(`exit code, native: ${native.exitCode}, JavaScript: ${js.exitCode}`);
    return differences;
  }
  if (js.sm === null) return [`no code in the sandbox: ${JSON.stringify(js.stderr)}, exit code ${js.exitCode}`];
  const { text, problems } = smText(js.sm);
  differences.push(...problems);
  if (text !== native.sml) {
    const a = native.sml.split("\n");
    const b = text.split("\n");
    const k = a.findIndex((line, j) => line !== b[j]);
    differences.push(`the code differs from line ${k + 1}: native ${JSON.stringify(a[k])}, JavaScript ${JSON.stringify(b[k])}`);
  }
  if (js.exitCode !== 0) differences.push(`exit code ${js.exitCode}`);
  if (!native.stderr.startsWith(js.stderr) || !/^(Warning: .*\n)*$/.test(js.stderr)) {
    differences.push(`warnings, native: ${JSON.stringify(native.stderr)}\n  warnings, JavaScript: ${JSON.stringify(js.stderr)}`);
  }
  return differences;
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
    let codes = 0;
    const limited = [];
    for (const r of results) {
      const different = DIFFERENT[r.name];
      const reason = different && different.modes.includes(r.mode) ? different.reason : null;
      const differences =
        r.mode === "sm"
          ? compareSm(r.native, r.js)
          : ["stdout", "stderr", "exitCode"]
              .filter((k) => (r.js.limited ? k === "stdout" && !r.native.stdout.startsWith(r.js.stdout) : r.native[k] !== r.js[k]))
              .map((k) => `${k}, native:     ${JSON.stringify(r.native[k])}\n  ${k}, JavaScript: ${JSON.stringify(r.js[k])}`);
      if (r.js.replayed === false) differences.push("the run again to the last step is not the same");
      if (r.mode === "sm" && r.native.sml !== null) codes++;
      if (r.js.limited) limited.push(`${r.name} -${r.mode}`);
      if (differences.length === 0 && !reason) continue;
      if (differences.length > 0 && reason) {
        console.log(`different, as expected (${reason}): ${r.file} -${r.mode}`);
        continue;
      }
      failures++;
      if (differences.length === 0) {
        console.log(`FAIL ${r.file} -${r.mode}: the same output, but listed as different (${reason})`);
        continue;
      }
      console.log(`FAIL ${r.file} -${r.mode}:`);
      for (const d of differences) console.log(`  ${d}`);
    }
    const slowest = [...results].sort((a, b) => b.time - a.time).slice(0, 5);
    console.log("slowest in JavaScript: " + slowest.map((r) => `${r.name} -${r.mode} ${(r.time / 1000).toFixed(1)} s`).join(", "));
    if (limited.length > 0) console.log(`longer than the limit of the debugger: ${limited.join(", ")}`);
    const programs = new Set(results.map((r) => r.file)).size;
    console.log(
      `${programs} programs, ${results.length} runs (-i, -s, the stack machine code: ${codes} compiled, the debugger in -i and -s): ` +
        `${results.length - failures} as expected, ${failures} failed (${((Date.now() - start) / 1000).toFixed(1)} s)`,
    );
    process.exit(failures === 0 ? 0 : 1);
  });
} else {
  const lama = require(workerData.lama)(require(workerData.lamac));
  // the debugger: the output of the last step, the warnings and the failure as the driver writes them
  const debug = (source, input, mode) => {
    const s = lama.debug(source, input, mode);
    if (!s.ok) return s;
    return {
      stdout: s.output(s.total),
      stderr: s.stderr + (s.failure ? s.failure + "\n" : ""),
      exitCode: s.exitCode,
      limited: s.limited,
      replayed: s.snapshot(s.total).step === s.total,
    };
  };
  parentPort.on("message", (job) => {
    const native = runNative(workerData, job.source, job.input, job.mode);
    const t0 = performance.now();
    const r =
      job.mode === "sm"
        ? lama.sm(job.source)
        : job.mode.length === 2
          ? debug(job.source, job.input, job.mode.slice(-1))
          : lama.run(job.source, job.input, job.mode);
    const js = { stdout: r.stdout, stderr: r.stderr, exitCode: r.exitCode, sm: r.sm, limited: r.limited, replayed: r.replayed };
    parentPort.postMessage({ name: job.name, file: job.file, mode: job.mode, native, js, time: performance.now() - t0 });
  });
}
