import { spawn } from "node:child_process";
import { readFile, writeFile } from "node:fs/promises";
import { run } from "node:test";
import { NodeSelectionError, planNodeSelection } from "./node_selection.mjs";

const [requestPath, resultPath] = process.argv.slice(2);
const request = JSON.parse(await readFile(requestPath, "utf8"));
const result = { version: 1, cases: [], groups: [], operations: [], incomplete: [],
  runtime: { node: process.version, node_executable: process.execPath } };

function failureDetail(error) {
  return String(error?.cause?.message ?? error?.message ?? error ?? "");
}

function reportIncomplete(group, kind, reason, diagnostic) {
  result.incomplete.push({ kind, files: group.files, reason, diagnostic });
}

function stateFor(file, files) {
  const state = files.get(file);
  if (!state) throw new Error(`Node suite reported an unknown file ${file}`);
  return state;
}

function classify(data, failure) {
  const error = data.details?.error;
  if (data.todo) return "todo";
  if (data.skip) return "skipped";
  if (!failure) return "passed";
  if (["cancelledByParent", "testAborted", "testTimeoutFailure", "hookFailed"].includes(error?.failureType)) return "cancelled";
  return "failed";
}

async function observeNodes(group, plan) {
  const startingIssues = result.incomplete.length;
  const files = new Map(plan.files.map((file) => [file, {tally: {}, stack: [], cases: [], suites: [], seen: new Map()}]));
  let summary;
  for await (const event of run({ files: plan.files, concurrency: 1, testNamePatterns: plan.testNamePatterns })) {
    const data = event.data;
    if (event.type === "test:stdout" || event.type === "test:stderr") {
      (event.type === "test:stdout" ? process.stdout : process.stderr).write(data.message);
    } else if (event.type === "test:diagnostic" && data.nesting != null) {
      process.stderr.write(`${data.message}\n`);
    } else if (event.type === "test:summary") {
      if (data.file) {
        const state = stateFor(data.file, files);
        if (state.summary) throw new Error(`Duplicate Node file summary for ${data.file}`);
        state.summary = data;
      } else {
        if (summary) throw new Error("Duplicate Node test summary");
        summary = data;
      }
    } else if (["test:start", "test:pass", "test:fail"].includes(event.type)) {
      const state = stateFor(data.file, files);
      if (event.type === "test:start") {
        state.stack.length = data.nesting;
        if (state.stack.some((item) => !item)) throw new Error("Node test parent was not reported");
        if (data.nesting > 0) state.stack[data.nesting - 1].children += 1;
        state.stack.push({name: data.name, children: 0});
        continue;
      }

      const error = data.details?.error;
      const failed = event.type === "test:fail";
      if (data.nesting === 0 && data.name === data.file) {
        if (failed && error?.failureType !== "subtestsFailed") state.fileError = failureDetail(error);
        continue;
      }
      const node = state.stack[data.nesting];
      if (node?.name !== data.name) throw new Error(`Unbalanced Node result for ${data.name}`);
      state.stack.length = data.nesting;
      const suitePath = state.stack.map((item) => item.name);
      const status = classify(data, failed);
      const details = {
        name: data.name, file: data.file, line: data.line, column: data.column,
        suite_path: suitePath, status, duration: data.details?.duration_ms / 1000,
        error_kind: error?.failureType, message: error ? failureDetail(error) : undefined,
      };
      const suite = data.details?.type === "suite";
      if (!suite) state.tally[status] = (state.tally[status] ?? 0) + 1;
      if (suite || node.children > 0 && ["subtestsFailed", undefined].includes(error?.failureType)) {
        state.suites.push(details);
        if (failed && error?.failureType !== "subtestsFailed") state.fileError = failureDetail(error);
        continue;
      }
      const key = JSON.stringify([...suitePath, data.name]);
      const occurrence = (state.seen.get(key) ?? 0) + 1;
      state.seen.set(key, occurrence);
      state.cases.push({
        ...details, occurrence, engine: "node", package: request.package, project: group.project,
        environment: "node", parameter_row: null, engine_id: JSON.stringify([key, occurrence]),
        independently_selectable: group.case_selection && status !== "cancelled" && !node.children,
        diagnostics: error ? [{message: failureDetail(error), stack: error.cause?.stack ?? error.stack}] : [],
      });
    }
  }
  if (!summary?.counts) throw new Error("Missing native Node run completion");
  const cases = [];
  const suites = [];
  for (const [file, state] of files) {
    if (!state.summary?.counts || state.fileError || !state.cases.length) {
      reportIncomplete(group, "setup", `Node file did not complete: ${file}`, state.fileError);
    } else if (!["passed", "failed", "cancelled", "skipped", "todo"].every((key) => (state.tally[key] ?? 0) === state.summary.counts[key])) {
      reportIncomplete(group, "execution", `Node native case counts disagree: ${file}`);
    }
    for (const item of state.cases) {
      if (state.seen.get(JSON.stringify([...item.suite_path, item.name])) !== 1) item.independently_selectable = false;
    }
    cases.push(...state.cases);
    suites.push(...state.suites);
  }
  if (plan.expected) {
    const identities = (paths) => paths.map((path) => JSON.stringify(path)).sort();
    const observed = cases.map((item) => [...item.suite_path, item.name]);
    if (JSON.stringify(identities(observed)) !== JSON.stringify(identities(plan.expected))) {
      reportIncomplete(group, "execution", "Node results differ from the qualified selection");
    }
  }
  if (result.incomplete.length === startingIssues && cases.some((item) => item.status === "cancelled" ||
      ["skipped", "todo"].includes(item.status) && !group.allowed_skips.includes(item.engine_id))) {
    reportIncomplete(group, "execution", "Node selected cases were skipped, cancelled or marked todo");
  }
  if (Boolean(summary.success) !== !cases.some((item) => item.status === "failed" || item.status === "cancelled") &&
      !result.incomplete.length) {
    reportIncomplete(group, "execution", "Node native run verdict disagrees with reported cases");
  }
  return { cases, suites, summary };
}

async function runOperation(group) {
  const [file] = group.files;
  const started = performance.now();
  const child = spawn(process.execPath, [file, ...group.args], { stdio: ["ignore", "inherit", "inherit"] });
  let error;
  child.on("error", (failure) => { error = failure; });
  const [exit, signal] = await new Promise((resolve) => child.once("close", (...args) => resolve(args)));
  const status = !error && exit === 0 ? "passed" : !error && exit === 1 ? "failed" : "unavailable";
  result.operations.push({ name: group.project, file, status, exit, signal, duration: (performance.now() - started) / 1000 });
  if (status === "unavailable") {
    reportIncomplete(group, "execution", `Script operation ${group.project} did not complete`, failureDetail(error ?? signal ?? exit));
  }
}

let active;
try {
  const prepared = [];
  for (const group of request.groups) {
    active = group;
    prepared.push({ group, plans: group.engine === "node" ? await planNodeSelection(request, group) : [] });
  }
  result.selected_count = prepared.reduce((count, item) => count + item.plans.reduce((sum, plan) => sum + (plan.expected?.length ?? plan.files.length), 0), 0);
  for (const [index, { group, plans }] of (request.preflight ? [] : prepared).entries()) {
    active = group;
    const startingIssues = result.incomplete.length;
    if (group.engine === "script") {
      await runOperation(group);
    } else {
      const observations = [];
      for (const plan of plans) observations.push(await observeNodes(group, plan));
      const cases = observations.flatMap((item) => item.cases);
      result.cases.push(...cases);
      if (result.incomplete.length === startingIssues && group.expected_cases != null && group.expected_cases !== cases.length) {
        reportIncomplete(group, "execution", `Expected ${group.expected_cases} Node cases, observed ${cases.length}`);
      }
      if (result.incomplete.length === startingIssues && cases.length && cases.every((item) => ["cancelled", "skipped", "todo"].includes(item.status))) {
        reportIncomplete(group, "execution", "No selected Node case executed");
      }
      result.groups.push({
        engine: "node", project: group.project, files: group.files, count: cases.length,
        suites: observations.flatMap((item) => item.suites), summaries: observations.map((item) => item.summary),
      });
    }
    if (request.fail_fast && [...result.cases, ...result.operations].some((item) => item.status === "failed")) {
      result.pending_files = prepared.slice(index + 1).flatMap((pending) => pending.group.files);
      break;
    }
  }
} catch (error) {
  if (error instanceof NodeSelectionError) result.refusal = error.message;
  reportIncomplete(active, "execution", "Node execution incomplete", failureDetail(error));
  console.error(error);
}
result.exit_code = result.incomplete.length ? 2 : [...result.cases, ...result.operations].some((item) => item.status === "failed") ? 1 : 0;
result.completed = true;
await writeFile(resultPath, JSON.stringify(result), { flag: "wx", mode: 0o600 });
process.exitCode = result.exit_code;
