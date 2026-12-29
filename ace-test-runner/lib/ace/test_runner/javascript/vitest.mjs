import { createRequire } from "node:module";
import { createHash } from "node:crypto";
import { readFile, writeFile } from "node:fs/promises";
import { isAbsolute, join, relative } from "node:path";
import { pathToFileURL } from "node:url";
import { caseIdentity, ExactSelectionError, selectExact } from "./vitest_selection.mjs";

const [requestPath, resultPath] = process.argv.slice(2);
const request = JSON.parse(await readFile(requestPath, "utf8"));
const resolveLocal = createRequire(join(request.root, "package.json"));
const contexts = [];
const result = { version: 1, cases: [], filtered_cases: [], incomplete: [], groups: [],
  runtime: { node: process.version, node_executable: process.execPath } };

function localDependency(name) {
  let path;
  try {
    path = resolveLocal.resolve(name);
  } catch {
    throw new Error(`Missing local dependency ${name} for ${request.package}. Install the project's locked dependencies.`);
  }
  const scoped = relative(request.repository, path);
  if (isAbsolute(scoped) || scoped.startsWith("..") || !scoped.split("/").includes("node_modules")) {
    throw new Error(`Dependency ${name} resolves outside the repository installation for ${request.package}`);
  }
  return path;
}

function errorText(error) {
  return String(error?.message ?? error);
}

function diagnostics(errors = []) {
  return errors.map((error) => ({ message: errorText(error), stack: error.stack }));
}

function projectKey(project, file) {
  return JSON.stringify([project, file]);
}

function environmentFor(group, file) {
  return group.file_environments?.[file] ?? group.environment;
}

function skipIdentity(test) {
  return JSON.stringify([test.file, test.suite_path, test.name, test.parameter_row ?? null, test.occurrence]);
}

const identities = (items) => items.map((item) => JSON.stringify([item.engine_id, caseIdentity(item), item.occurrence])).sort();

function casesIn(module, group) {
  const occurrences = new Map();
  const cases = Array.from(module.children.allTests(), (test) => {
    const path = [];
    for (let parent = test.parent; parent.type === "suite"; parent = parent.parent) {
      path.unshift(parent.name);
    }
    const title = [...path, test.name];
    const key = JSON.stringify(title);
    const occurrence = (occurrences.get(key) ?? 0) + 1;
    occurrences.set(key, occurrence);
    const outcome = test.result();
    const details = test.diagnostic();
    return {
      engine: "vitest",
      package: request.package,
      project: test.project.name,
      environment: environmentFor(group, module.moduleId),
      file: module.moduleId,
      line: test.location?.line,
      column: test.location?.column,
      suite_path: path,
      name: test.name,
      parameter_row: test.options.each ? test.name : null,
      occurrence,
      engine_id: test.id,
      independently_selectable: group.case_selection,
      mode: test.options.mode,
      duration: details ? details.duration / 1000 : null,
      retries: details?.retryCount ?? 0,
      status: test.options.mode === "todo" ? "todo" : outcome.state,
      message: outcome.errors?.[0]?.message ?? outcome.note,
      diagnostics: diagnostics(outcome.errors),
    };
  });
  for (const test of cases) {
    if (occurrences.get(JSON.stringify([...test.suite_path, test.name])) !== 1) {
      test.independently_selectable = false;
    }
  }
  return cases;
}

function suiteErrors(suite) {
  return suite.errors().concat(
    suite.children.array().filter((child) => child.type === "suite").flatMap(suiteErrors),
  );
}

function readNative(result, group) {
  const { testModules, unhandledErrors } = result;
  if (unhandledErrors.length) {
    throw new Error(unhandledErrors.map(errorText).join("; "));
  }
  const expected = new Set(group.files.map((file) => projectKey(group.project, file)));
  const cases = [];
  for (const module of testModules) {
    if (!expected.delete(projectKey(module.project.name, module.moduleId))) {
      throw new Error(`Unexpected Vitest result for ${module.project.name} / ${module.moduleId}`);
    }
    const errors = suiteErrors(module);
    if (errors.length) {
      throw new Error(`${module.moduleId}: ${errors.map(errorText).join("; ")}`);
    }
    const observed = casesIn(module, group);
    if (!observed.length) throw new Error(`No native Vitest cases in ${module.moduleId}`);
    cases.push(...observed);
  }
  if (expected.size) throw new Error(`Missing Vitest results for ${[...expected].join(", ")}`);
  if (new Set(cases.map((test) => test.engine_id)).size !== cases.length) {
    throw new Error("Duplicate native Vitest case IDs");
  }
  return cases;
}

async function prepare(createVitest, group) {
  const workers = group.lines || group.native_cases ? 1 : (group.workers ?? 1);
  const workerOptions = workers === 1 ? { fileParallelism: false } : {};
  const context = await createVitest("test", {
    root: group.engine_root ?? request.root,
    config: group.config ?? undefined,
    project: group.project ? [group.project] : undefined,
    run: true,
    watch: false,
    ui: false,
    api: false,
    maxWorkers: workers,
    maxConcurrency: 1,
    ...workerOptions,
    allowOnly: false,
    update: false,
    includeTaskLocation: true,
    coverage: { enabled: false },
    typecheck: { enabled: false },
    reporters: [{
      onUserConsoleLog(log) {
        const output = log.type === "stderr" ? process.stderr : process.stdout;
        output.write(log.content);
      },
    }],
    cache: false,
  }, { cacheDir: join(request.scratch, `vite-${contexts.length}`) }, {
    packageInstaller: {
      async ensureInstalled(dependencies) {
        for (const name of [dependencies].flat()) localDependency(name);
        return true;
      },
    },
  });
  contexts.push(context);
  const project = context.projects.find((item) => item.name === group.project);
  if (!project) throw new Error(`Vitest project ${JSON.stringify(group.project)} is unavailable`);
  if (project.config.browser.enabled || project.config.environment !== group.environment) {
    throw new Error(`Vitest project ${JSON.stringify(group.project)} does not use declared environment ${group.environment}`);
  }
  if (project.config.testNamePattern || project.config.tagsFilter) {
    throw new Error(`Vitest project ${JSON.stringify(group.project)} filters its own cases. Use an unfiltered project in ACE.`);
  }
  const allowedSkips = new Set();
  for (const file of group.files) {
    const source = await readFile(file, "utf8");
    const environment = source.match(/@(?:vitest|jest)-environment\s+([^\s*]+)/)?.[1] ?? group.environment;
    if (environment !== environmentFor(group, file)) {
      throw new Error(`${file} uses ${environment}, expected ${environmentFor(group, file)}`);
    }
    const skips = group.skip_identities?.filter((item) => item.file === file) ?? [];
    if (skips.length) {
      const digest = createHash("sha256").update(source).digest("hex");
      for (const item of skips) {
        if (item.source_sha256 === digest) allowedSkips.add(skipIdentity(item));
      }
    }
  }
  const inventory = await context.globTestSpecifications(group.files);
  const specs = group.files.map((file) => {
    const matches = inventory.filter((candidate) => candidate.project === project && candidate.moduleId === file);
    if (matches.length !== 1) {
      throw new Error(`File ${file} has ${matches.length} owners in Vitest project ${JSON.stringify(group.project)}`);
    }
    return matches[0];
  });
  return { context, specs, group, allowedSkips };
}

let active;
let phase = "setup";
try {
  process.env.UPDATE_SNAPSHOT = "none";
  process.env.VITEST_SKIP_INSTALL_CHECKS = "1";
  const runner = localDependency("vitest/node");
  const manifest = JSON.parse(await readFile(localDependency("vitest/package.json"), "utf8"));
  if (!manifest.version.startsWith("4.")) throw new Error(`Expected local Vitest 4, found ${manifest.version}`);
  result.runtime.vitest = manifest.version;
  result.runtime.executable = runner;
  const { createVitest } = await import(pathToFileURL(runner));
  const prepared = [];
  for (const group of request.groups) {
    active = group;
    prepared.push(await prepare(createVitest, group));
  }
  // Collect only admitted Vitest modules. No test body starts before all
  // runtime owners and required native cases in this package are validated.
  for (const [index, item] of prepared.entries()) {
    active = item.group;
    if (request.collected_inventory) {
      const observed = request.collected_inventory[index];
      if (!Array.isArray(observed) || !observed.length || active.lines || active.native_cases || request.preflight) {
        throw new Error("Cannot use the project fixture's separate Vitest collection");
      }
      item.selection = { specs: item.specs };
      item.inventory = observed;
      continue;
    }
    item.cases = readNative(await item.context.collectTests(item.specs), active);
    if (active.expected_cases != null && item.cases.length !== active.expected_cases) {
      throw new Error(`Expected ${active.expected_cases} Vitest cases, collected ${item.cases.length}`);
    }
    item.selection = selectExact(item.specs, item.cases, active);
    item.inventory = identities(item.cases);
  }
  if (request.preflight) {
    result.selected_count = prepared.reduce((count, item) => count + item.selection.selected.length, 0);
    result.collected_inventory = prepared.map((item) => item.inventory);
  }
  for (const [index, { context, group, inventory, selection, allowedSkips }] of (request.preflight ? [] : prepared).entries()) {
    active = group;
    phase = "execution";
    const observed = readNative(await context.runTestSpecifications(selection.specs), group);
    const executionInventory = identities(observed);
    if (JSON.stringify(executionInventory) !== JSON.stringify(inventory)) {
      const expected = new Set(inventory), actual = new Set(executionInventory);
      const missing = inventory.filter((item) => !actual.has(item));
      const added = executionInventory.filter((item) => !expected.has(item));
      throw new Error(`Vitest cases changed between collection and execution. Missing ${missing.length}, added ${added.length}. ${JSON.stringify({ missing: missing.slice(0, 3), added: added.slice(0, 3) })}`);
    }
    const selectedIds = new Set((selection.selected ?? observed).map((test) => test.engine_id));
    const completed = observed.filter((test) => selectedIds.has(test.engine_id));
    const filtered = observed.filter((test) => !selectedIds.has(test.engine_id));
    if (filtered.some((test) => !["skipped", "todo"].includes(test.status) || test.duration != null)) {
      throw new Error("Vitest ran a case outside the verified selection");
    }
    result.filtered_cases.push(...filtered.map((test) => ({ ...test, status: "filtered_out" })));
    result.cases.push(...completed);
    const unfinished = completed.filter((test) => test.status === "pending" ||
      (["skipped", "todo"].includes(test.status) &&
        !group.allowed_skips.includes(test.engine_id) && !allowedSkips.has(skipIdentity(test))));
    if (unfinished.length || completed.every((test) => ["skipped", "todo"].includes(test.status))) {
      result.incomplete.push({
        kind: "incomplete", files: group.files, reason: "Vitest selected cases did not complete",
        diagnostic: unfinished.map((test) => `${test.status}: ${[...test.suite_path, test.name].join(" > ")}`).join("; "),
      });
    }
    result.groups.push({ project: group.project, environment: group.environment, files: group.files, count: completed.length,
      ...(group.scope ? { scope: group.scope } : {}) });
    if (request.fail_fast && completed.some((test) => test.status === "failed")) {
      result.pending_files = prepared.slice(index + 1).flatMap((pending) => pending.group.files);
      break;
    }
  }
} catch (error) {
  if (error instanceof ExactSelectionError && phase === "setup") result.refusal = errorText(error);
  result.incomplete.push({
    kind: phase,
    files: active?.files ?? [],
    reason: phase === "setup" ? "Vitest setup failed" : "Vitest execution incomplete",
    diagnostic: errorText(error),
  });
  console.error(error);
} finally {
  for (const context of contexts) {
    const cleanupErrors = [];
    const logger = context.logger;
    const logError = logger.error;
    // Vitest 4 reports rejected teardown promises to its logger and resolves
    // close(). Observe that invocation directly instead of interpreting logs.
    logger.error = function (message, ...details) {
      cleanupErrors.push(...(details.length ? details : [message]));
      return Reflect.apply(logError, this, [message, ...details]);
    };
    try {
      await context.close();
    } catch (error) {
      cleanupErrors.push(error);
    } finally {
      logger.error = logError;
    }
    if (cleanupErrors.length) {
      delete result.refusal;
      result.incomplete.push({
        kind: "cleanup", files: [], reason: "Vitest cleanup failed",
        diagnostic: cleanupErrors.map(errorText).join("; "),
      });
    }
  }
}

const engineExit = process.exitCode ?? 0;
const failed = result.cases.some((test) => test.status === "failed");
if (![0, 1].includes(engineExit) || ((engineExit === 1) !== failed && !result.incomplete.length)) {
  result.incomplete.push({ kind: "incomplete", files: [], reason: `Vitest process status disagrees with reported results (${engineExit})` });
}
result.exit_code = result.incomplete.length ? 2 : failed ? 1 : 0;
result.completed = true;
await writeFile(resultPath, JSON.stringify(result), { flag: "wx", mode: 0o600 });
process.exitCode = result.exit_code;
