import { createRequire } from "node:module";
import { readFile } from "node:fs/promises";
import { isAbsolute, join, relative } from "node:path";
import { pathToFileURL } from "node:url";

const suites = new Set(["suite", "describe"]);
const tests = new Set(["test", "it"]);
const hooks = new Set(["before", "after", "beforeEach", "afterEach"]);
const safeImports = new Set(["node:assert", "node:assert/strict", "node:fs", "node:fs/promises", "node:path", "node:url"]);

export class NodeSelectionError extends Error {}

function refuse(file, why) {
  throw new NodeSelectionError(`${why}. Run the declared Node file explicitly: ${file}`);
}

async function parser(request, file) {
  const projectRequire = createRequire(join(request.root, "package.json"));
  const path = (() => {
    try { return projectRequire.resolve("typescript"); } catch { return undefined; }
  })();
  const owner = path && relative(request.repository, path);
  if (!owner || isAbsolute(owner) || owner.startsWith("..") || !owner.split("/").includes("node_modules")) {
    refuse(file, "Exact Node selection needs the repository's installed TypeScript parser");
  }
  return (await import(pathToFileURL(path))).default;
}

function declarations(ts, source, file) {
  const tree = ts.createSourceFile(file, source, ts.ScriptTarget.Latest, true);
  if (tree.parseDiagnostics.length) refuse(file, "Node declaration source is malformed");
  const bindings = new Map();
  const entries = [];

  function imports(statement) {
    const spec = statement.moduleSpecifier;
    if (!ts.isStringLiteral(spec)) refuse(file, "Node import cannot be classified");
    if (safeImports.has(spec.text)) return;
    if (spec.text !== "node:test") refuse(file, "Imports can register dynamic Node tests");
    const clause = statement.importClause;
    if (clause?.name) bindings.set(clause.name.text, "test");
    if (!clause?.namedBindings) return;
    if (!ts.isNamedImports(clause.namedBindings)) refuse(file, "Node test aliases cannot be resolved");
    for (const binding of clause.namedBindings.elements) {
      bindings.set(binding.name.text, (binding.propertyName ?? binding.name).text);
    }
  }

  function visitCallback(node) {
    if (ts.isIdentifier(node) && (bindings.has(node.text) || ["eval", "Function", "require", "process"].includes(node.text))) {
      refuse(file, "A Node callback can register additional cases");
    }
    if (node.kind === ts.SyntaxKind.ImportKeyword) refuse(file, "A dynamic import can register additional Node cases");
    ts.forEachChild(node, visitCallback);
  }

  function collect(statements, path, topLevel = false) {
    for (const statement of statements) {
      if (topLevel && ts.isImportDeclaration(statement)) {
        imports(statement);
        continue;
      }
      if (!ts.isExpressionStatement(statement) || !ts.isCallExpression(statement.expression)) {
        refuse(file, "Node registration contains dynamic statements");
      }
      const { expression, arguments: args } = statement.expression;
      const binding = ts.isPropertyAccessExpression(expression) ? expression.expression : expression;
      const modifier = ts.isPropertyAccessExpression(expression) ? expression.name.text : null;
      const kind = ts.isIdentifier(binding) && bindings.get(binding.text);
      if (modifier && !["skip", "todo"].includes(modifier)) refuse(file, "Node declaration modifier is unsupported");
      const isHook = hooks.has(kind);
      if (!tests.has(kind) && !suites.has(kind) && !isHook) refuse(file, "Node test registration is not a literal");
      const [name, callback] = isHook ? [undefined, args[0]] : args;
      const callable = callback && (ts.isArrowFunction(callback) || ts.isFunctionExpression(callback));
      if (args.length > (isHook ? 1 : 2) || (callback && !callable) || (!callable && modifier !== "todo" && modifier !== "skip")) {
        refuse(file, "Node test options or callback cannot be resolved statically");
      }
      if (callable && callback.parameters.length) refuse(file, "A Node callback with context can register dynamic subtests");
      if (isHook) {
        visitCallback(callback.body);
        continue;
      }
      if (!name || !ts.isStringLiteralLike(name)) refuse(file, "Node test names must be string literals");
      const full = [...path, name.text];
      const line = tree.getLineAndCharacterOfPosition(statement.getStart(tree)).line + 1;
      entries.push({name: name.text, path: full, suite: suites.has(kind), line});
      if (suites.has(kind)) {
        if (!callable || !ts.isBlock(callback.body) || callback.modifiers?.length) refuse(file, "Node suite registration needs a synchronous block");
        collect(callback.body.statements, full);
      } else if (callable) {
        visitCallback(callback.body);
      }
    }
  }

  collect(tree.statements, [], true);
  return entries;
}

const namePattern = (name) => new RegExp(`^${name.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}(?![\\s\\S])`, "u");

export async function planNodeSelection(request, group) {
  if (!group.native_cases && !group.lines) return [{ files: group.files }];
  const supported = ["22", "24"].includes(process.versions.node.split(".")[0]);
  const plans = [];
  for (const file of group.files) {
    if (!supported) refuse(file, `Exact Node selection has no verified filter semantics on ${process.version}`);
    const ts = await parser(request, file);
    const entries = declarations(ts, await readFile(file, "utf8"), file);
    const requests = (group.native_cases ?? []).filter((item) => item.file === file);
    const lines = group.lines?.[file] ?? [];
    const selected = [...requests, ...lines].map((selector) => {
      const matches = entries.filter((entry) => !entry.suite && (typeof selector === "number" ?
        entry.line === selector : JSON.stringify(entry.path) === JSON.stringify([...selector.suite_path, selector.name])));
      if (matches.length !== 1) refuse(file, `Node selector resolved to ${matches.length} declarations`);
      const [match] = matches;
      const pattern = namePattern(match.path.join(" ").trim());
      const admitted = entries.filter((entry) => pattern.test(entry.name) || pattern.test(entry.path.join(" ").trim()));
      if (admitted.length !== 1 || admitted[0] !== match) refuse(file, "Native Node name filtering is ambiguous");
      return { pattern, path: match.path };
    });
    if (!selected.length || new Set(selected.map((item) => JSON.stringify(item.path))).size !== selected.length) {
      refuse(file, "Node selection is empty or duplicated");
    }
    plans.push({ files: [file], testNamePatterns: selected.map((item) => item.pattern), expected: selected.map((item) => item.path) });
  }
  return plans;
}
