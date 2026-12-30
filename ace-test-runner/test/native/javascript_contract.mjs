// Invoke explicitly from a disposable npm fixture with locked TypeScript,
// Vitest 4 and @playwright/test. No downloads or browsers are required.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import AcePlaywrightReporter from "../../lib/ace/test_runner/javascript/playwright_reporter.mjs";

const repository = process.cwd();
const scratchRoot = join(repository, ".ace-local", "test");
mkdirSync(scratchRoot, { recursive: true });
const root = mkdtempSync(join(scratchRoot, "ace-adapters-"));
function fixture(name, text) {
  const file = join(root, name);
  writeFileSync(file, text, { flag: "wx" });
  return file;
}

function execute(engine, group, expected = 0) {
  const script = fileURLToPath(new URL("../../lib/ace/test_runner/javascript/" + engine + ".mjs", import.meta.url));
  const scratch = mkdtempSync(join(root, "job-"));
  const request = join(scratch, "request.json");
  const result = join(scratch, "result.json");
  writeFileSync(request, JSON.stringify({
    root, repository, scratch, package: "probe",
    groups: [{ engine, environment: "node", project: "unit", allowed_skips: [], case_selection: true, ...group }],
  }));
  const child = spawnSync(process.execPath, [script, request, result], { cwd: root, encoding: "utf8", timeout: 30000 });
  assert.equal(child.status, expected, child.error?.message ?? child.stderr);
  const report = JSON.parse(readFileSync(result, "utf8"));
  assert.equal(report.exit_code, expected);
  assert.equal(report.completed, true);
  return report;
}

try {
  for (const [mode, serial, unknown] of [["parallel", false, false], ["serial", true, false], ["changed", true, true], [undefined, true, true]]) {
    const reporter = new AcePlaywrightReporter();
    const parent = { _parallelMode: mode, project: () => ({ name: "unit", use: {} }) };
    reporter.onBegin({ rootDir: root }, { allTests: () => [{ parent, location: {} }], suites: [] });
    const [test] = reporter.observation.inventory;
    assert.deepEqual([test.serial, test.unknown_mode], [serial, unknown]);
  }
  fixture("package.json", '{"name":"probe","type":"module"}');
  for (const engine of ["node", "vitest"]) {
    const file = fixture(engine + ".test.mjs", [
      'import { test } from "' + (engine === "node" ? "node:test" : "vitest") + '";',
      'test("selected", () => {});',
      'test("excluded", () => { throw Error("wrong case"); });',
    ].join("\n"));
    const group = { files: [file], lines: { [file]: [2] } };
    if (engine === "vitest") {
      group.config = fixture("vitest.config.mjs", 'export default { test: { name: "unit", include: ["vitest.test.mjs"] } };');
    }
    const result = execute(engine, group);
    assert.deepEqual(result.cases.map(item => [item.name, item.status]), [["selected", "passed"]]);
    if (engine === "node") {
      const both = execute(engine, { files: [file] }, 1);
      assert.deepEqual(both.cases.map(item => item.status), ["passed", "failed"]);
    }
  }

  const config = fixture("playwright.config.cjs", String.raw`module.exports = { projects: [
    { name: "setup", testMatch: /.*\.setup\.cjs/ },
    { name: "unit", dependencies: ["setup"], testMatch: /.*\.spec\.cjs/ }
  ] };`);
  const prefix = 'const {test} = require("@playwright/test");\n';
  for (const name of ["first", "second"]) fixture(name + ".setup.cjs", prefix + 'test("prepare", async () => {});');
  const spec = fixture("only.spec.cjs", prefix + [
    'test("selected", async () => {});',
    'test("excluded", async () => { throw Error("wrong case"); });',
    'test.describe.serial("sequence", () => {',
    '  test("paired", async () => {});',
    '});',
  ].join("\n"));
  const group = { files: [spec], config, browser: "chromium", prerequisites: ["setup"] };
  const result = execute("playwright", { ...group, lines: { [spec]: [2] } });
  assert.deepEqual(result.cases.map(item => item.name), ["selected"]);
  assert.equal(result.groups[0].prerequisites.length, 2);
  const refused = execute("playwright", { ...group, lines: { [spec]: [5] } }, 2);
  assert.match(refused.refusal, /indivisible/);
  console.log("Verified Node, Vitest and Playwright selections, prerequisites and serial refusal");
} finally {
  rmSync(root, { recursive: true, force: true });
}
