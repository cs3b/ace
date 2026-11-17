import { execFile } from "node:child_process";
import { promisify } from "node:util";
const execute = promisify(execFile);

export async function observeHitl(cwd, config) {
  const options = { cwd, timeout: config.timeoutMs, maxBuffer: 1024 * 1024, encoding: "utf8" };
  for (const source of config.syncRoutes) {
    // One source per project: each entry names the project hitl config and,
    // when several hermes_native routes exist there, the route to reconcile.
    const argv = ["sync", "--config", source.config];
    if (source.route !== undefined) argv.push("--route", source.route);
    const { stdout } = await execute("ace-hitl-hermes", argv, options);
    const result = JSON.parse(stdout);
    if (!Array.isArray(result.errors) || result.errors.length) throw new Error("Native synchronization incomplete");
  }
  const { stdout } = await execute("ace-overseer", ["observe", "--owner", config.recipient, "--scope", config.scope, "--limit", String(config.maxEvents)], options);
  const result = JSON.parse(stdout);
  if (!result?.sources || typeof result.sources !== "object" || Array.isArray(result.sources) ||
      Object.keys(result.sources).length === 0) throw new Error("Observation source health is missing");
  return result;
}

export async function processReports(cwd, config, signal) {
  const { stdout } = await execute("ace-overseer", ["process-reports", "--json",
    "--owner", config.recipient, "--scope", config.scope],
    { cwd, signal, maxBuffer: 8 * 1024 * 1024, encoding: "utf8" });
  const result = JSON.parse(stdout);
  if (!Array.isArray(result?.outcomes) || result.dry_run !== false)
    throw new Error("Invalid report-processing receipt");
  return result;
}

