import { writeFile } from "node:fs/promises";

function description(test) {
  const project = test.parent.project();
  const path = [];
  let serial = false;
  let unknownMode = false;
  for (let parent = test.parent; parent; parent = parent.parent) {
    if (parent.type === "describe") path.unshift(parent.title);
    // Playwright exposes serial mode only on its native suite. A reporter
    // schema change must not silently turn a serial group into single cases.
    if (!["none", "default", "parallel", "serial"].includes(parent._parallelMode)) unknownMode = true;
    if (parent._parallelMode === "serial") serial = true;
  }
  return {
    engine_id: test.id, project: project.name, browser: project.use.browserName ?? project.use.defaultBrowserType ?? "chromium",
    file: test.location.file, line: test.location.line, column: test.location.column,
    suite_path: path, name: test.title, variant: test.repeatEachIndex ?? 0,
    expected: test.expectedStatus, retries: test.retries, serial: serial || unknownMode, unknown_mode: unknownMode,
  };
}

function errorDetails(error) {
  return { message: error.message ?? error.value, stack: error.stack, location: error.location };
}

export default class AcePlaywrightReporter {
  constructor() {
    this.observation = { inventory: [], projects: [], errors: [], attempts: [] };
    this.hookFailures = new WeakMap();
  }

  printsToStdio() { return false; }

  onBegin(config, suite) {
    this.observation.root = config.rootDir;
    this.observation.inventory = suite.allTests().map(description);
    this.observation.projects = suite.suites.map((entry) => {
      const project = entry.project();
      return { name: project.name, dependencies: project.dependencies ?? [], teardown: project.teardown };
    });
  }

  onError(error) {
    this.observation.errors.push(errorDetails(error));
  }

  onStepEnd(_test, attempt, step) {
    if (step.category === "hook" && step.error) {
      const errors = this.hookFailures.get(attempt) ?? [];
      errors.push(errorDetails(step.error));
      this.hookFailures.set(attempt, errors);
    }
  }

  onTestEnd(test, attempt) {
    // The Playwright dispatcher synthesizes an error without a test stack or
    // location when its worker vanishes before reporting an outcome.
    const lostWorker = attempt.errors.some((error) => !error.stack && !error.location &&
      /^(?:Error: )?worker process exited unexpectedly \(code=.*signal=.*\)$/.test(error.message ?? ""));
    this.observation.attempts.push({
      ...description(test),
      status: attempt.status, retry: attempt.retry, duration: attempt.duration / 1000,
      diagnostics: attempt.errors.map(errorDetails), hook_errors: this.hookFailures.get(attempt) ?? [],
      lost_worker: lostWorker,
      attachments: attempt.attachments.map(({ name, path, contentType }) => ({ name, path, content_type: contentType })),
    });
  }

  onEnd(result) {
    this.observation.status = result.status;
  }

  async onExit() {
    this.observation.completed = true;
    await writeFile(process.env.ACE_PLAYWRIGHT_OBSERVATION, JSON.stringify(this.observation), { flag: "wx", mode: 0o600 });
  }
}
