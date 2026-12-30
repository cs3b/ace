import { spawn } from "node:child_process";
import { createRequire } from "node:module";
import { mkdir, readFile, realpath, writeFile } from "node:fs/promises";
import { isAbsolute, join, relative } from "node:path";
import { fileURLToPath } from "node:url";

const [requestPath, resultPath] = process.argv.slice(2);
const request = JSON.parse(await readFile(requestPath, "utf8"));
const resolveLocal = createRequire(join(request.root, "package.json"));
const reporter = fileURLToPath(new URL("./playwright_reporter.mjs", import.meta.url));
const result = { version: 1, cases: [], incomplete: [], groups: [],
  runtime: { node: process.version, node_executable: process.execPath } };

class SelectionError extends Error {}

const within = (base, child) => {
  const path = relative(base, child);
  return path !== "" && !isAbsolute(path) && path !== ".." && !path.startsWith("../");
};
const text = (error) => String(error?.message ?? error);
const same = (left, right) => JSON.stringify(left) === JSON.stringify(right);
const ids = (cases) => cases.map((test) => test.engine_id).sort();
const identity = (test) => [test.project, test.browser ?? test.environment, test.file, test.suite_path, test.name, test.variant ?? test.parameter_row ?? 0];

function local(name) {
  const file = resolveLocal.resolve(name);
  if (!within(request.repository, file) || !relative(request.repository, file).split("/").includes("node_modules")) {
    throw new Error(`Playwright resolves outside the repository installation: ${file}`);
  }
  return file;
}

async function native(cli, group, scratch, output, phase, selectors) {
  const observation = join(scratch, `${phase}.json`);
  const argv = [cli, "test", "--config", group.config, "--project", group.project, "--reporter", reporter,
    "--output", output, "--workers", "1", "--retries", "0", "--forbid-only"];
  if (phase !== "execution") argv.push("--list");
  argv.push(...selectors);
  const child = spawn(process.execPath, argv, {
    env: { ...process.env, ACE_PLAYWRIGHT_OBSERVATION: observation },
    stdio: ["ignore", "inherit", "inherit"],
  });
  let error;
  child.on("error", (failure) => { error = failure; });
  const [exit, signal] = await new Promise((resolve) => child.once("close", (...args) => resolve(args)));
  if (error || signal || ![0, 1].includes(exit)) throw new Error(`Playwright process did not complete: ${text(error ?? signal ?? exit)}`);
  const receipt = JSON.parse(await readFile(observation, "utf8"));
  if (receipt.completed !== true || (receipt.status === "passed") !== (exit === 0)) {
    throw new Error("Playwright exit disagrees with native completion");
  }
  return receipt;
}

function verifyInventory(receipt, group) {
  if (receipt.errors.length || receipt.status !== "passed") {
    throw new SelectionError(receipt.errors.map(text).join("; ") || `Cannot collect Playwright project ${group.project}`);
  }
  const primary = receipt.inventory.filter((item) => item.project === group.project);
  const prerequisites = receipt.inventory.filter((item) => item.project !== group.project);
  const prerequisiteProjects = receipt.projects.map((item) => item.name).filter((name) => name !== group.project).sort();
  if (!same(prerequisiteProjects, [...group.prerequisites].sort()) ||
      prerequisites.some((item) => !group.prerequisites.includes(item.project))) {
    throw new SelectionError(`Playwright prerequisites differ for ${group.project}. Declare its full setup and teardown project scope.`);
  }
  if (!primary.length || primary.some((item) => !group.files.includes(item.file) || item.browser !== group.browser)) {
    throw new SelectionError(`Playwright project ${group.project} has no matching cases or uses a different browser or file owner`);
  }
  if (receipt.inventory.some((item) => item.retries !== 0 || !within(request.repository, item.file))) {
    throw new SelectionError("Playwright selected cases must use zero retries and repository-owned files");
  }
  if (new Set(ids(receipt.inventory)).size !== receipt.inventory.length) throw new SelectionError("Duplicate native Playwright IDs");
  return { primary, prerequisites };
}

function qualify(primary, group) {
  if (!group.native_cases && !group.lines) return primary;
  const selections = [];
  for (const [file, lines] of Object.entries(group.lines ?? {})) {
    for (const line of lines) {
      selections.push(primary.filter((test) => test.file === file && test.line === line));
    }
  }
  for (const prior of group.native_cases ?? []) {
    selections.push(primary.filter((test) => same(identity(test), identity(prior))));
  }
  if (!selections.length || selections.some((selection) => selection.length !== 1)) {
    const sizes = selections.map((matches) => matches.length).join(", ");
    throw new SelectionError(`Playwright selector did not identify one case per request (${sizes}). Select the browser project and file explicitly.`);
  }
  const selected = selections.map(([test]) => test);
  if (selected.some((test) => test.serial) || new Set(ids(selected)).size !== selected.length) {
    const action = group.explicit_scope
      ? `Run ${group.explicit_scope.map((part) => JSON.stringify(part)).join(" ")} explicitly.`
      : `Declare a module for ${group.project} and run that project scope explicitly.`;
    const reason = selected.some((test) => test.unknown_mode) ? "Unrecognized Playwright suite mode. " : "";
    throw new SelectionError(`${reason}Playwright selection requires an indivisible group. ${action}`);
  }
  return selected;
}

async function prepare(cli, group, index) {
  const scratch = join(request.scratch, `playwright-${index}`);
  await mkdir(scratch, { recursive: true, mode: 0o700 });
  const artifactRoot = request.artifacts ?? request.scratch;
  const output = join(artifactRoot, `project-${index}`);
  const escapedFiles = group.files.map((file) => `${file.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}$`);
  const inventory = await native(cli, group, scratch, output, "inventory", escapedFiles);
  const { primary, prerequisites } = verifyInventory(inventory, group);
  if (group.files.some((file) => !primary.some((test) => test.file === file))) {
    throw new SelectionError(`A required spec has no cases in ${group.project}`);
  }
  if (group.expected_cases != null && primary.length !== group.expected_cases) {
    throw new SelectionError(`Expected ${group.expected_cases} Playwright cases, collected ${primary.length}`);
  }
  const selected = qualify(primary, group);
  const testList = join(scratch, "selected.txt");
  const qualified = Boolean(group.native_cases || group.lines);
  const entries = qualified ? selected.map((test) => [test.file, ...test.suite_path, test.name])
    : group.files.map((file) => [file]);
  const lines = entries.map(([file, ...title]) => {
    const pieces = [relative(inventory.root, file), ...title];
    if (pieces.some((piece) => !piece || piece !== piece.trim() || /[›\r\n]/.test(piece))) {
      throw new SelectionError("Playwright test list cannot encode this exact title. Select the file explicitly.");
    }
    return [`[${group.project}]`, ...pieces].join(" › ");
  });
  await writeFile(testList, lines.join("\n") + "\n", { flag: "wx", mode: 0o600 });
  const selectors = ["--test-list", testList];
  const verification = verifyInventory(await native(cli, group, scratch, output, "qualified", selectors), group);
  if (!same(ids(verification.primary), ids(selected)) || !same(ids(verification.prerequisites), ids(prerequisites))) {
    throw new SelectionError("Native Playwright test list changed the selected cases or prerequisites");
  }
  return { group, scratch, output, selectors, selected, prerequisites, qualified };
}

async function attachments(attempt, artifactRoot) {
  const records = [];
  const root = await realpath(artifactRoot).catch(() => undefined);
  if (!root) return records;
  for (const item of attempt.attachments) {
    if (!item.path) continue;
    const path = await realpath(item.path).catch(() => undefined);
    if (path && within(root, path)) {
      records.push({ ...item, path: `artifacts/${relative(root, path)}` });
    }
  }
  return records;
}

async function runGroup(cli, plan) {
  const { group, scratch, output, selectors, selected, prerequisites } = plan;
  const receipt = await native(cli, group, scratch, output, "execution", selectors);
  if (!same(ids(receipt.inventory), ids([...selected, ...prerequisites]))) {
    throw new Error("Playwright inventory changed before execution");
  }
  const copies = new Map();
  const known = new Set(ids(receipt.inventory));
  for (const attempt of receipt.attempts) {
    if (!known.has(attempt.engine_id) || copies.has(attempt.engine_id) || attempt.retry !== 0) {
      throw new Error("Playwright executed an unexpected case or retry");
    }
    copies.set(attempt.engine_id, { ...attempt, attachments: await attachments(attempt, request.artifacts ?? request.scratch) });
  }
  const prerequisitesObserved = prerequisites.map((item) => copies.get(item.engine_id) ?? { ...item, status: "pending" });
  const cases = selected.map((test) => {
    const attempt = copies.get(test.engine_id);
    const observed = attempt?.status;
    let status = "pending";
    if (observed === "skipped") status = "skipped";
    if (observed === "passed" || observed === "failed") status = observed === test.expected ? "passed" : "failed";
    if (attempt?.lost_worker || attempt?.hook_errors.length || ["timedOut", "interrupted"].includes(observed)) status = "pending";
    return {
      ...test, status, engine: "playwright", package: request.package, environment: test.browser,
      parameter_row: test.variant, occurrence: 1, attempts: attempt ? [attempt] : [],
      duration: attempt?.duration ?? null, message: attempt?.diagnostics[0]?.message,
      diagnostics: attempt?.diagnostics ?? [], independently_selectable: group.case_selection && !test.serial,
      explicit_scope: group.explicit_scope,
    };
  });
  result.cases.push(...cases);
  const blocked = cases.some((test) => test.status === "pending" ||
    test.status === "skipped" && !group.allowed_skips.includes(test.engine_id));
  const failedPrerequisites = prerequisitesObserved.filter((test) => test.status !== "passed" || test.hook_errors?.length);
  if (receipt.errors.length || failedPrerequisites.length || blocked || cases.every((test) => test.status === "skipped")) {
    const diagnostic = [...receipt.errors.map(text), ...failedPrerequisites.flatMap((test) => test.diagnostics?.map(text) ?? []),
      ...cases.filter((test) => test.status === "pending").flatMap((test) => test.diagnostics.map(text))].join("; ");
    result.incomplete.push({ kind: "execution", engine: "playwright", files: group.files, explicit_scope: group.explicit_scope,
      reason: "Playwright setup, execution or cleanup incomplete", diagnostic });
  } else if ((receipt.status === "failed") !== cases.some((test) => test.status === "failed")) {
    throw new Error("Playwright native verdict differs from the verified cases");
  }
  result.groups.push({
    engine: "playwright", project: group.project, browser: group.browser, files: group.files,
    count: cases.length, prerequisites: prerequisitesObserved, status: receipt.status,
  });
}

let active;
try {
  const cli = local("@playwright/test/cli");
  result.runtime.playwright = JSON.parse(await readFile(local("@playwright/test/package.json"), "utf8")).version;
  result.runtime.executable = cli;
  const plans = [];
  for (const [index, group] of request.groups.entries()) {
    active = group;
    plans.push(await prepare(cli, group, index));
  }
  result.selected_count = plans.reduce((count, item) => count + item.selected.length, 0);
  for (const [index, plan] of (request.preflight ? [] : plans).entries()) {
    active = plan.group;
    await runGroup(cli, plan);
    if (request.fail_fast && result.cases.some((test) => test.status === "failed")) {
      result.pending_files = plans.slice(index + 1).flatMap(({ group }) => group.files);
      break;
    }
  }
} catch (error) {
  if (error instanceof SelectionError) result.refusal = text(error);
  result.incomplete.push({ kind: "execution", engine: "playwright", files: active?.files ?? [], explicit_scope: active?.explicit_scope,
    reason: "Playwright execution evidence unavailable", diagnostic: text(error) });
  console.error(error);
}
result.exit_code = result.incomplete.length ? 2 : result.cases.some((test) => test.status === "failed") ? 1 : 0;
result.completed = true;
await writeFile(resultPath, JSON.stringify(result), { flag: "wx", mode: 0o600 });
process.exitCode = result.exit_code;
