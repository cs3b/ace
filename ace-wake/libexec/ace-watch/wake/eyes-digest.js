// Bounded, readable digests for every model-visible eyes surface (task
// 8yf.t.imq). Wakes, ace_eyes tool results and /eyes notifications render
// semantic deltas — never full pending maps, 64-hex keys/revisions or
// receipt timings. Exact revisions stay internal to the Eyes bookkeeping
// (eyes.js); acknowledgement resolves short ids inside the tool.

/** Hard character bound for any rendered eyes text. */
export const MAX_STATUS_CHARS = 2048;

/** Hard line bound for rendered status and wake text. */
export const MAX_STATUS_LINES = 10;

/** Maximum characters for one event note fragment. */
export const MAX_NOTE_CHARS = 120;

/** Maximum detail lines rendered before the omitted marker appears. */
const MAX_DETAIL_LINES = 8;

const HEX64 = /^[a-f0-9]{64}$/;
export { HEX64 };

const WAKE_GUIDANCE = "Read the original state owners. Reconcile uncertain effects; " +
  "never repeat external actions on wake alone. Settlement alone is not acknowledgement.";

export const clip = (value, max) => {
  const text = String(value ?? "")
    .replace(/[\u0000-\u001f\u007f-\u009f]/g, " ")
    .replace(/\s+/g, " ").trim();
  return text.length > max ? `${text.slice(0, Math.max(0, max - 1))}…` : text;
};

const countable = (value) => value !== undefined && value !== null && value !== "" &&
  Number.isInteger(Number(value));

const TRUNCATION_MARKER = "… [ace-eyes: truncated]";

/** Enforce the hard character bound, reserving room for the marker. */
export function boundText(text, max = MAX_STATUS_CHARS) {
  const source = String(text ?? "");
  if (Buffer.byteLength(source) <= max) return source;
  const limit = Math.max(0, max - Buffer.byteLength(TRUNCATION_MARKER));
  let prefix = "", used = 0;
  for (const character of source) {
    const bytes = Buffer.byteLength(character);
    if (used + bytes > limit) break;
    prefix += character; used += bytes;
  }
  return prefix + TRUNCATION_MARKER;
}

/** How many of `lines` land fully inside boundText's preserved prefix: a line
 * cut at the character bound no longer presents what it carries. */
function fullyVisibleLines(lines, max = MAX_STATUS_CHARS) {
  const joined = lines.join("\n");
  if (Buffer.byteLength(joined) <= max) return lines.length;
  const limit = Math.max(0, max - Buffer.byteLength(TRUNCATION_MARKER));
  let used = 0;
  let count = 0;
  for (const line of lines) {
    const add = Buffer.byteLength(line) + (count > 0 ? 1 : 0);
    if (used + add > limit) break;
    used += add;
    count += 1;
  }
  return count;
}

/** Keep only candidates whose presenting line is fully inside the text. */
function presentedWithinCharBound(candidates, lines, max = MAX_STATUS_CHARS) {
  const visible = fullyVisibleLines(lines, max);
  return candidates
    .filter((entry) => entry.line < visible)
    .map(({ key, revision }) => ({ key, revision }));
}

const basename = (value) =>
  typeof value === "string" && value ? value.split("/").filter(Boolean).pop() : undefined;

const has = (value) => typeof value === "string" && value.length > 0;

/** The short, ackable reference of an observation event — never a hash. */
function shortRef(event) {
  if (has(event.source_id) && !HEX64.test(event.source_id)) return event.source_id.slice(0, 64);
  if (has(event.id) && !HEX64.test(event.id)) return event.id.slice(0, 64);
  switch (event.type) {
    case "worktree":
    case "executor": {
      const base = basename(event.path);
      if (base) return base.slice(0, 64);
      break;
    }
    case "project-session":
    case "project-ready":
      if (has(event.project)) return String(event.project).slice(0, 64);
      break;
    case "pr":
    case "pr-activity":
      if (has(event.forge) && countable(event.number)) return `${event.forge}#${event.number}`.slice(0, 64);
      break;
    case "issues":
      if (has(event.forge)) return event.forge.slice(0, 64);
      break;
    default:
      break;
  }
  return undefined;
}

function statusWord(event) {
  return clip(event.result ?? event.status ?? event.state ?? "changed", 40);
}

function subjectNote(kind, event, ref) {
  const task = event.task ?? event.assignment;
  const tail = has(task) ? ` (task ${clip(task, 24)})` : "";
  switch (kind) {
    case "report":
      return `report ${ref} ${statusWord(event)}${tail}`;
    case "question":
      return `question ${ref} awaiting answer${tail}`;
    case "task":
    case "overseer-task": {
      const title = has(event.title) ? ` "${clip(event.title, 48)}"` : "";
      return `${kind} ${ref}${title} → ${statusWord(event)}`;
    }
    case "assignment": {
      const progress = has(event.progress) ? ` (${clip(event.progress, 24)})` : "";
      return `assignment ${ref} ${statusWord(event)}${progress}`;
    }
    case "pr": {
      const title = has(event.title) ? ` "${clip(event.title, 48)}"` : "";
      const draft = event.draft === true ? " (draft)" : "";
      return `pr ${ref} ${statusWord(event)}${draft}${title}`;
    }
    case "pr-activity": {
      const title = has(event.title) ? ` "${clip(event.title, 48)}"` : "";
      return `pr activity ${ref} ${clip(event.event_kind ?? "activity", 24)} by ${clip(event.author ?? "?", 24)}${title}`;
    }
    case "issues":
      return `issues ${ref}: ${countable(event.count) ? Number(event.count) : "?"} open`;
    case "worktree": {
      const branch = has(event.branch) ? ` (${clip(event.branch, 48)})` : "";
      return `worktree ${ref}${branch} changed`;
    }
    case "executor":
      return `executor ${ref} ${event.active === true ? "active" : "idle"}`;
    case "project-session":
      return `project session ${ref} ${clip(event.state ?? event.status ?? "changed", 40)}`;
    case "project-ready":
      return `project ${ref} overseer session ready`;
    default:
      return `${kind} ${ref} ${statusWord(event)}`;
  }
}

function sourceNote(event) {
  const name = clip(sourceRef(event) ?? "source", 40);
  if (event.status === "degraded") return `source ${name} degraded — ${clip(event.error, 64)}`;
  return `source ${name} healthy`;
}

function sourceRef(event) {
  if (has(event.project)) return String(event.project).slice(0, 64);
  const key = event.source_key ?? event.key;
  if (has(key) && key.startsWith("source:")) return key.slice("source:".length, 64 + 7);
  if (has(key) && !HEX64.test(key)) return key.slice(0, 64);
  return undefined;
}

/**
 * One-line semantic identity of an observation event: kind, short reference
 * and a bounded note. No keys, revisions or private content.
 *
 * @param {object} event Validated observation event row.
 * @returns {{kind: string, ref: string|undefined, note: string}}
 */
export function describeEvent(event) {
  const kind = has(event?.type) ? clip(event.type, 40) : "event";
  if (kind === "source-health") {
    return { kind, ref: sourceRef(event), note: clip(sourceNote(event), MAX_NOTE_CHARS) };
  }
  const ref = shortRef(event ?? {});
  const safeRef = ref === undefined ? undefined : clip(ref, 64);
  const note = !safeRef ? `${kind} changed`
    : kind === "event" ? `${safeRef} changed`
    : subjectNote(kind, event ?? {}, safeRef);
  const description = { kind, ref: safeRef, note: clip(note, MAX_NOTE_CHARS) };
  // Only local HITL ids can be looked up through the manager's inbox.
  // Never infer identity or worker allocation from clipped display text.
  if (event?.type === "report" && event.status === "recorded" &&
      event.task === null && event.assignment === null && !event.commission_report &&
      event.project == null && event.source_id == null) {
    description.unboundReport = true;
  }
  return description;
}

/**
 * Tolerant view of a persisted pending entry: sessions restored from older
 * snapshots may lack descriptors and still render without leaking hashes.
 *
 * @param {object} entry Pending entry ({id, revision, kind?, ref?, note?}).
 * @returns {{kind: string, ref: string|undefined, note: string}}
 */
export function describeEntry(entry) {
  if (entry && typeof entry.note === "string" && entry.note) {
    return { kind: entry.kind ?? "event", ref: entry.ref, note: entry.note };
  }
  return { kind: "event", ref: undefined, note: "event changed (restored session state)" };
}

function nextAction(entry, pending) {
  if (process.env.ACE_EYES_REPORTS_ONLY === "1") {
    if (entry.kind === "report" && pending.unboundReport === true) {
      // Numbered collision references are not HITL event ids.
      if (pending.id !== entry.ref || typeof entry.ref !== "string" ||
          !/^[A-Za-z0-9][A-Za-z0-9:._-]{0,63}$/.test(entry.ref) || HEX64.test(entry.ref)) {
        return "ambiguous report; leave it pending";
      }
      return `ace_manage ${JSON.stringify({ action: "intake", id: entry.ref })} ` +
        "then read the exact unrestricted event before judgment; preserve holds";
    }
    return entry.kind === "report"
      ? "use ace_eyes action process-reports only if authorized"
      : "check the owner and leave it pending";
  }
  switch (entry.kind) {
    case "source-health":
      return "inspect ace-overseer observe for this source; repair at its owner before accepting work";
    case "report":
      return "run ace_eyes action process-reports to adopt completed reports and acknowledge them";
    case "question":
      return entry.ref ? `answer via ace-hitl, then run ace_eyes action ack id ${entry.ref}`
        : "answer via ace-hitl, then run ace_eyes action status for details";
    case "deadline":
      return entry.ref ? `handle it, then run ace_eyes action ack id deadline:${entry.ref}`
        : "handle it, then run ace_eyes action status for details";
    default:
      return entry.ref ? `handle it, then run ace_eyes action ack id ${entry.ref}` :
        "handle it, then run ace_eyes action status for details";
  }
}

/** The entries actually included in renderWake's text: the delivery budget
 * prefix of the batch, exactly within the character bound. The runtime
 * records these revisions as presented so acknowledgement stays honest. */
export function wakePresentation(batch, omitted = 0) {
  const { lines, rows } = wakeLayout(batch, omitted);
  return presentedWithinCharBound(
    rows.map((row, index) => ({ ...row, line: index + 1 })), lines.slice(0, MAX_STATUS_LINES));
}

function wakeLayout(batch, omitted = 0) {
  const total = Array.isArray(batch) ? batch.length : 0;
  const pairs = (Array.isArray(batch) ? batch : []).slice(0, wakeDetailBudget(total, omitted));
  const pendingOverflow = Number(omitted) > 0;
  const entries = pairs.map(([, value]) => describeEntry(value));
  // The header reports the whole delivered batch; the prefix below shows as
  // many readable lines as the layout budget allows, with overflow markers.
  const lines = [`[ace-eyes] ${total} pending change${total === 1 ? "" : "s"}:`];
  entries.forEach((entry, i) => {
    const pending = pairs[i][1];
    // Keep untrusted result text out of the report intake instruction.
    const note = process.env.ACE_EYES_REPORTS_ONLY === "1" && pending?.unboundReport === true
      ? "report recorded" : entry.note;
    lines.push(`- ${note} — ${nextAction(entry, pending)}`);
  });
  if (pairs.length < total) lines.push(`(+${total - pairs.length} more in this batch — run ace_eyes action status)`);
  if (pendingOverflow) lines.push(`(+${Number(omitted)} more pending — run ace_eyes action status)`);
  lines.push(WAKE_GUIDANCE);
  return { lines, rows: pairs.map(([key, value]) => ({ key: String(key ?? ""), revision: String(value?.revision ?? "") })) };
}

const wakeDetailBudget = (count, omitted = 0) => {
  const batchOverflow = count > MAX_DETAIL_LINES;
  const pendingOverflow = Number(omitted) > 0;
  return Math.max(0, MAX_STATUS_LINES - 2 - (batchOverflow ? 1 : 0) - (pendingOverflow ? 1 : 0));
};

/**
 * Wake text for one delivered batch: the semantic delta plus the next action.
 *
 * @param {Array<[string, object]>} batch Delivered [key, pending entry] pairs.
 * @param {number} [omitted] Pending changes beyond the delivered batch.
 * @returns {string}
 */
export function renderWake(batch, omitted = 0) {
  return boundText(wakeLayout(batch, omitted).lines.slice(0, MAX_STATUS_LINES).join("\n"));
}

function sourcesHealth(sources) {
  const rows = Object.entries(sources ?? {});
  if (rows.length === 0) return { summary: "", degraded: [] };
  const degraded = rows.filter(([, source]) => source?.status !== "ok");
  const summary = degraded.length === 0 ? `sources: ${rows.length} ok`
    : `sources: ${rows.length - degraded.length} ok, ${degraded.length} degraded`;
  return { summary, degraded };
}

const decisionNeeded = (entry) => entry.kind === "question";

/**
 * Shared layout for the compact status overview and its presentation record.
 * `presented` carries the pending entries whose notes are actually rendered,
 * so acknowledgement can be held to the revision the model was shown.
 */
function statusLayout(snapshot, { filter } = {}) {
  const { summary, sources, pending, deadlines = 0 } = snapshot ?? {};
  const state = !summary?.enabled ? "eyes off" : summary?.retired ? "eyes retired"
    : summary?.breaker ? `eyes breaker: ${summary.breaker.reason ?? "unknown"}`
    : summary?.observationUnavailable ? "eyes observation unavailable" : "eyes observing";
  const health = sourcesHealth(sources);
  const all = (Array.isArray(pending) ? pending : []).map(([key, value]) => ({
    key, revision: value?.revision, ...describeEntry(value),
  }));
  const wanted = typeof filter === "string" && filter.trim() ? filter.trim().toLowerCase() : undefined;
  const selected = wanted
    ? all.filter((entry) => entry.kind === wanted || (entry.ref ?? "").toLowerCase().includes(wanted))
    : [
      // Observation failures first, then decision-needed events, then the rest
      // in insertion order — critical blockers are never silently displaced.
      ...all.filter((entry) => entry.kind === "source-health" && entry.note.includes("degraded")),
      ...all.filter((entry) => decisionNeeded(entry)),
      ...all.filter((entry) => !decisionNeeded(entry) &&
        !(entry.kind === "source-health" && entry.note.includes("degraded"))),
    ];

  const headParts = [state];
  if (summary?.enabled && !summary.retired) {
    // A filtered view names its share of the backlog so the model can never
    // read the selected count as the whole pending set.
    const pendingPhrase = !wanted && selected.length === 0 ? "no changes pending"
      : wanted && selected.length === 0 ? `no matches · ${all.length} pending`
      : wanted ? `pending ${selected.length} of ${all.length}` : `pending ${selected.length}`;
    headParts.push(pendingPhrase);
    headParts.push(`wakes ${summary.wakes ?? 0}/${summary.wakeLimit ?? "?"} this hour`);
    if (summary.wakeLimitedUntil) headParts.push(`wake-limited until ${new Date(summary.wakeLimitedUntil).toISOString()}`);
    if (deadlines > 0) headParts.push(`deadlines ${deadlines}`);
  }
  if (health.summary && (summary?.enabled || health.degraded.length > 0)) headParts.push(health.summary);

  const lines = [headParts.join(" · ")];
  if (wanted && selected.length === 0) lines.push(`no pending event matches "${clip(filter, 64)}"`);
  // Degraded sources are always named with their error head, even without a
  // pending health marker — observation failures are never silently hidden.
  // Beyond the line budget each hidden group gets its own omitted marker.
  const degradedNames = new Set();
  const degradedRows = health.degraded.map(([rawName, source]) => {
    const name = clip(rawName, 64);
    degradedNames.add(name);
    const error = source?.error ? ` — ${clip(source.error, 64)}` : "";
    return `- source ${name} degraded${error}`;
  });
  const visible = selected.filter((entry) =>
    !(entry.kind === "source-health" && entry.note.includes("degraded") && degradedNames.has(entry.ref)));
  const detailTexts = [...degradedRows, ...visible.map((entry) => `- ${entry.note}`)];
  const capacity = Math.max(0, MAX_STATUS_LINES - lines.length);
  // Reserve one marker line per hidden group; iterate to a stable layout —
  // markers shrink the shown budget, which can hide one more group.
  let markers = 0;
  let shown = capacity;
  for (let pass = 0; pass < 3; pass += 1) {
    shown = Math.max(0, capacity - markers);
    const hiddenDegraded = degradedRows.length - Math.min(degradedRows.length, shown);
    const hiddenPending = visible.length - Math.max(0, shown - degradedRows.length);
    const next = (hiddenDegraded > 0 ? 1 : 0) + (hiddenPending > 0 ? 1 : 0);
    if (next === markers) break;
    markers = next;
  }
  const finalHiddenDegraded = degradedRows.length - Math.min(degradedRows.length, shown);
  const shownVisible = Math.max(0, shown - degradedRows.length);
  const renderedDegradedNames = new Set(health.degraded.slice(0, Math.min(degradedRows.length, shown)).map(([rawName]) => clip(rawName, 64)));
  const detailStart = lines.length;
  for (const text of detailTexts.slice(0, shown)) lines.push(text);
  if (finalHiddenDegraded > 0) {
    // No filter can enlarge the degraded-row budget, so the marker stays honest
    // about what is hidden instead of advertising an escape that repeats it.
    lines.push(`(+${finalHiddenDegraded} degraded sources omitted)`);
  }
  if (visible.length > shownVisible) {
    const omitted = visible.length - shownVisible;
    const kinds = {};
    for (const entry of visible.slice(shownVisible)) kinds[entry.kind] = (kinds[entry.kind] ?? 0) + 1;
    const hint = Object.entries(kinds).sort((a, b) => b[1] - a[1])[0]?.[0] ?? "event";
    lines.push(`(+${omitted} omitted — ace_eyes action status filter ${hint})`);
  }
  return {
    lines,
    presented: [
      ...visible.slice(0, shownVisible).map((entry, position) => (
        { key: entry.key, revision: entry.revision, line: detailStart + Math.min(degradedRows.length, shown) + position })),
      // A degraded source's pending entry renders through the live degraded
      // row (same name and note) — that row presents it just as honestly.
      ...all.filter((entry) => entry.kind === "source-health" && entry.note.includes("degraded") &&
        renderedDegradedNames.has(entry.ref)).map((entry) => ({
          key: entry.key, revision: entry.revision,
          line: detailStart + health.degraded.findIndex(([name]) => name === entry.ref),
        })),
    ],
  };
}

/**
 * Compact current overview for ace_eyes status and /eyes status: at most
 * MAX_STATUS_LINES lines and MAX_STATUS_CHARS. Decision-needed events first;
 * degraded sources are always visible; larger backlogs group behind an
 * omitted count with a filter hint. A healthy idle observation is one line.
 *
 * @param {object} snapshot {summary, sources, pending, deadlines}.
 * @param {{filter?: string}} [options] Optional kind/id substring filter.
 * @returns {string}
 */
export function renderStatus(snapshot, options = {}) {
  return boundText(statusLayout(snapshot, options).lines.slice(0, MAX_STATUS_LINES).join("\n"));
}

/** The pending entries actually included in renderStatus's text. */
export function statusPresentation(snapshot, options = {}) {
  const { lines, presented } = statusLayout(snapshot, options);
  return presentedWithinCharBound(presented, lines.slice(0, MAX_STATUS_LINES));
}

function countsPhrase(counts) {
  const order = ["success", "needs_answer", "error", "duplicate", "unmatched"];
  const phrase = order.filter((name) => Number(counts?.[name] ?? 0) > 0)
    .map((name) => `${counts[name]} ${name}`).join(", ");
  return phrase || "none";
}

function processingLayout(processing, pendingAfter = 0) {
  const outcomes = Array.isArray(processing?.outcomes) ? processing.outcomes : [];
  const acknowledged = outcomes.filter((row) =>
    row.acknowledge === true && row.accepted === true && row.cleanup === "complete").length;
  const header = `process-reports: ${outcomes.length} outcome${outcomes.length === 1 ? "" : "s"} — ${countsPhrase(processing?.counts)}`;
  const footer = `acknowledged ${acknowledged} completed report revision(s); ${Number(pendingAfter)} pending change(s) remain`;
  const format = (shown) => {
    const lines = [header];
    for (const row of shown) {
      const message = has(row.message) ? ` — ${clip(row.message, 140)}` : "";
      lines.push(`- ${clip(row.event_id ?? "?", 64)} ${clip(row.status ?? "unknown", 24)}${message}`);
    }
    if (outcomes.length > shown.length) lines.push(`(+${outcomes.length - shown.length} more outcomes)`);
    return [...lines, footer];
  };
  const fits = (lines) => Buffer.byteLength(lines.join("\n")) <= MAX_STATUS_CHARS;
  let shown = outcomes.slice(0, MAX_STATUS_LINES - 2);
  let lines = format(shown);
  if (shown.length < outcomes.length || !fits(lines)) {
    // The owner classifies new matches. Preserve its order within each
    // group and never reorder the actual receipt used for acknowledgment.
    const active = row => ["success", "error", "needs_answer"].includes(row.status);
    shown = outcomes.filter(active).concat(outcomes.filter(row => !active(row))).slice(0, MAX_STATUS_LINES - 3);
    lines = format(shown);
    // Keep the omitted count and acknowledgment summary even for UTF-8.
    while (shown.length && !fits(lines)) {
      shown.pop();
      lines = format(shown);
    }
  }
  return { lines, rows: shown.map((row, index) => ({ key: row.key, revision: row.revision, line: index + 1 })) };
}

/** The receipt rows actually rendered, with their exact key/revision: the
 * runtime binds them against current pending entries so the digest presents
 * nothing it does not name. Rows are numbered by render position before
 * filtering, so a key-less row cannot shift another row's line. */
export function processingPresentation(processing, pendingAfter = 0) {
  const { lines, rows } = processingLayout(processing, pendingAfter);
  return presentedWithinCharBound(
    rows.filter((row) => typeof row.key === "string" && typeof row.revision === "string"),
    lines.slice(0, MAX_STATUS_LINES));
}

/**
 * Outcome digest for one process-reports receipt: statuses, per-event lines
 * with bounded messages, and the acknowledgement tail. Operational failures
 * never reach this renderer — they surface as tool errors.
 *
 * @param {object} processing Validated process-reports receipt.
 * @param {number} [pendingAfter] Pending change count after acknowledgements.
 * @returns {string}
 */
export function renderProcessing(processing, pendingAfter = 0) {
  return boundText(processingLayout(processing, pendingAfter).lines.slice(0, MAX_STATUS_LINES).join("\n"));
}
