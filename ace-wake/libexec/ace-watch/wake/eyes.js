import { createHash } from "node:crypto";
import { clip, describeEvent, HEX64, MAX_NOTE_CHARS } from "./eyes-digest.js";

const hash = (value) => createHash("sha256").update(JSON.stringify(value)).digest("hex");
export const EYES_ENTRY = "ace-wake-eyes";
export const defaults = { intervalSeconds: 30, maxEvents: 500, maxObservationsPerHour: 120, maxWakesPerHour: 20,
  timeoutMs: 60000, maxErrors: 3, maxPending: 2000, scope: "current", recipient: "self", syncRoutes: [] };

export function validateConfig(input) {
  if (!input || typeof input !== "object" || Array.isArray(input) ||
      Object.keys(input).some(key => !Object.hasOwn(defaults, key))) throw new Error("Invalid eyes configuration");
  const config = { ...defaults, ...input };
  for (const [key, min, max] of [["intervalSeconds", 1, 3600], ["maxEvents", 1, 2000],
    ["maxObservationsPerHour", 1, 3600], ["maxWakesPerHour", 1, 1000], ["timeoutMs", 100, 120000], ["maxErrors", 1, 10], ["maxPending", 1, 10000]]) {
    if (!Number.isInteger(config[key]) || config[key] < min || config[key] > max) throw new Error(`Invalid ${key}`);
  }
  if (typeof config.recipient !== "string" || !/^[a-zA-Z0-9_-]{1,64}$/.test(config.recipient)) throw new Error("Invalid observer recipient");
  const validSource = (p) => typeof p === "object" && p !== null && typeof p.config === "string" && p.config.startsWith("/") &&
    (p.route === undefined || (typeof p.route === "string" && /^[a-zA-Z0-9_-]{1,64}$/.test(p.route)));
  if (!["current", "all"].includes(config.scope) || !Array.isArray(config.syncRoutes) || config.syncRoutes.length > 10 ||
      config.syncRoutes.some((p) => !validSource(p))) throw new Error("Invalid eyes sources");
  return config;
}

/** Observation/delivery bookkeeping in the existing Pi session, not a work
 * queue. It never starts tasks or accepts reports on behalf of their owner. */
export class Eyes {
  constructor({ snapshot, save, observe, deliver, now = Date.now, status = () => {}, deliveryStatus = () => "accepted", canDeliver = () => true, selectDelivery = rows => rows, onObserved = () => {}, consumeTerminal = () => false, onObservationUnavailable = () => {} }) {
    this.s = structuredClone(snapshot || { enabled: false, retired: false, config: defaults,
      pending: {}, acknowledged: {}, deadlines: {}, breaker: null, errors: 0, window: null });
    this.s.config = validateConfig(this.s.config);
    for (const key of ["pending", "acknowledged", "deadlines"])
      if (!this.s[key] || typeof this.s[key] !== "object" || Array.isArray(this.s[key])) throw new Error("Invalid persisted eyes state");
    // Migrate legacy (pre-0.5.0) pending entries: they carry no descriptors,
    // so no id form could ever address them and they would accumulate toward
    // the retention breaker. Give each a unique synthetic ref and a note that
    // names it, keeping the restored session operable without exposing hashes.
    const takenRefs = new Set(Object.values(this.s.pending)
      .filter((entry) => entry.ref !== undefined).flatMap((entry) => [entry.ref, `${entry.kind}:${entry.ref}`]));
    let restored = 0;
    for (const entry of Object.values(this.s.pending)) {
      if (entry.ref !== undefined) continue;
      do { restored += 1; entry.ref = `restored-${restored}`; } while (takenRefs.has(entry.ref) || takenRefs.has(`${entry.kind ?? "event"}:${entry.ref}`));
      takenRefs.add(entry.ref); takenRefs.add(`${entry.kind ?? "event"}:${entry.ref}`);
      entry.kind = entry.kind ?? "event";
      entry.note = clip(`${entry.note ?? "unrecognized event from an older session"} — ack id ${entry.ref}`, MAX_NOTE_CHARS);
    }
    if (typeof this.s.enabled !== "boolean" || typeof this.s.retired !== "boolean" ||
        !Number.isInteger(this.s.errors) || this.s.errors < 0) throw new Error("Invalid persisted eyes state");
    this.save = save; this.observe = observe; this.deliver = deliver; this.now = now; this.status = status;
    this.deliveryStatus = deliveryStatus; this.canDeliver = canDeliver; this.onObserved = onObserved;
    this.onObservationUnavailable = onObservationUnavailable;
    this.consumeTerminal = consumeTerminal; this.selectDelivery = selectDelivery;
    this.busy = null; this.delivering = false; this.disposed = false;
    // A process restart does not imply receipt acknowledgement. Reconcile the
    // same pending revisions; business-effect idempotence remains with .5.4.
    this.inflight = false;
    this.sent = new Map();
    // Revisions actually rendered to the model this session (wake prefix and
    // status details). Ref-based acknowledgement is held to them: a stale view
    // can never discard a newer revision it has not seen. In-memory by design:
    // after a restart nothing is considered presented until re-rendered.
    this.presented = new Map();
    this.lastDelivery = new Map();
    this.generation = 0;
  }
  /** Record the revisions the model was just shown (wake prefix or status). */
  markPresented(entries) {
    for (const { key, revision } of Array.isArray(entries) ? entries : []) {
      if (typeof key === "string" && key && typeof revision === "string" && revision) this.presented.set(key, revision);
    }
  }
  /** Bind raw receipt rows to current pending entries: only a row whose
   * exact revision is still pending becomes presented, so a report digest
   * authorizes nothing beyond the outcomes it actually names. */
  markReceiptPresented(rows) {
    for (const { key, revision } of Array.isArray(rows) ? rows : []) {
      if (typeof key === "string" && key && typeof revision === "string" && revision &&
          this.s.pending[key]?.revision === revision) {
        this.presented.set(key, this.s.pending[key].revision);
      }
    }
  }
  persist() { this.save(structuredClone(this.s)); this.status(this.summary()); }
  summary() { return { enabled: this.s.enabled, retired: this.s.retired, pending: Object.keys(this.s.pending).length,
    deadlines: Object.keys(this.s.deadlines).length,
    breaker: this.s.breaker, errors: this.s.errors + Number(this.s.observationUnavailable === true),
    observationUnavailable: this.s.observationUnavailable === true,
    observations: this.s.window?.count || 0, wakes: this.s.window?.wakes || 0,
    wakeLimit: this.s.config.maxWakesPerHour, wakeLimitedUntil: this.wakeLimitedUntil() }; }
  wakeLimitedUntil() {
    const window = this.s.window;
    if (!window || (window.wakes || 0) < this.s.config.maxWakesPerHour) return null;

    const until = window.start + 3600000;
    return this.now() < until ? until : null;
  }
  start(config) {
    if (this.disposed) throw new Error("Disposed observer cannot start");
    if (this.delivering) throw new Error("Observer cannot reconfigure during delivery");
    if (this.s.retired) throw new Error("Retired actor cannot restart its eyes; hand off pending to its owner");
    if (this.s.breaker) throw new Error("Resolve breaker with explicit resume first");
    const next = validateConfig(config);
    this.generation++; this.s.config = next; this.s.enabled = true; this.persist();
  }
  block(reason) {
    if (!this.s.breaker) { this.s.breaker = { reason, at: this.now() }; this.persist(); }
  }
  async resume() {
    if (this.disposed) throw new Error("Disposed observer cannot resume");
    if (this.delivering) throw new Error("Observer cannot resume during delivery");
    if (this.s.retired) throw new Error("Retired actor cannot resume");
    // Explicit operator action; check source/transport readiness without a model
    // request. Quota availability must have been verified by the owner.
    const generation = ++this.generation;
    const result = await this.observe(this.s.config);
    if (this.disposed || generation !== this.generation) throw new Error("Observer changed during resume");
    this.validate(result);
    this.onObserved(result);
    this.s.observationUnavailable = false;
    // Explicit reconciliation permits retrying an unconfirmed notification.
    // Keep confirmed deliveries suppressed until their exact revision is acked.
    if (this.s.breaker?.reason === "notification-unconfirmed") {
      for (const [key, revision] of this.lastDelivery) {
        if (this.sent.get(key) === revision) this.sent.delete(key);
      }
      this.lastDelivery.clear();
    }
    this.s.breaker = null; this.s.errors = 0; this.s.window = null; this.inflight = false;
    this.s.enabled = true; this.persist();
    await this.tick();
  }
  retire() { this.generation++; this.s.enabled = false; this.s.retired = true; this.persist(); }
  dispose() { this.disposed = true; this.generation++; }
  quota(message) {
    if (/quota|insufficient.?(?:credit|balance)|billing.?limit|budget.?exceed|usage.?limit|rate.?limit|\b429\b/i.test(String(message))) this.block("quota-or-budget");
  }
  deadline(name, at, operationRevision) {
    if (!/^[a-zA-Z0-9][a-zA-Z0-9_-]{0,63}$/.test(name) || !Number.isSafeInteger(at) || at < 0 || typeof operationRevision !== "string" || !/^[a-zA-Z0-9._:-]{1,128}$/.test(operationRevision)) throw new Error("Invalid deadline");
    const key = `deadline:${name}`;
    delete this.s.pending[key];
    this.sent.delete(key); this.inflight = this.sent.size > 0;
    this.s.deadlines[name] = { at, operationRevision }; this.persist();
  }
  cancelDeadline(name) {
    if (!Object.hasOwn(this.s.deadlines, name)) throw new Error(`No deadline named ${clip(name, 64)} is registered`);
    delete this.s.deadlines[name]; delete this.s.pending[`deadline:${name}`];
    this.sent.delete(`deadline:${name}`); this.inflight = this.sent.size > 0; this.persist();
  }
  ack(key, revision) {
    if (this.s.pending[key]?.revision !== revision && this.sent.get(key) !== revision)
      throw new Error("Ack does not match an observed pending or delivered revision");
    this.s.acknowledged[key] = revision;
    if (this.s.pending[key]?.revision === revision) delete this.s.pending[key];
    this.sent.delete(key);
    this.inflight = this.sent.size > 0; this.persist();
  }
  /** Resolve a short id from the digest to exactly one pending event. Exact
   * keys (deadline:<name>, composite kind:ref) win over bare refs; a restored
   * entry's non-hash persisted id is accepted as a last resort. Ambiguity and
   * unknown ids are refused without side effects, and an ambiguous id names
   * its bounded candidates instead of advising the form that was refused. */
  /** Resolve a short id to exactly one pending event and acknowledge it.
   * Model-facing paths (ace_eyes tool) require the revision to have been
   * presented this session and hold stale views to the presented revision.
   * The operator /eyes ack command runs under explicit human authority: it
   * acknowledges the current pending revision the operator just viewed. */
  ackByRef(ref, { presentationRequired = true } = {}) {
    if (typeof ref !== "string" || !ref.trim()) throw new Error("Ack requires a pending event id from ace_eyes status");
    const wanted = ref.trim();
    const candidates = Object.entries(this.s.pending).filter(([, value]) =>
      value.ref === wanted || `${value.kind}:${value.ref}` === wanted ||
      (typeof value.id === "string" && value.id && !HEX64.test(value.id) && value.id === wanted));
    if (candidates.length === 0) {
      throw new Error(`No pending event matches ${clip(wanted, 64)}; run ace_eyes action status for current pending ids`);
    }
    if (candidates.length > 1) {
      const named = candidates.slice(0, 3).map(([, value]) => clip(value.note ?? `${value.kind ?? "event"}:${value.ref ?? ""}`, 60));
      const more = candidates.length > named.length ? ` (+${candidates.length - named.length} more)` : "";
      const advice = wanted.includes(":")
        ? "no id form disambiguates identical identities; handle one at its owner, the other stays pending"
        : "ack each by its unique kind:id";
      throw new Error(`Ambiguous id ${clip(wanted, 64)} matches ${candidates.length} pending events — ${named.join(" | ")}${more}; ${advice}`);
    }
    const [key, value] = candidates[0];
    if (presentationRequired) {
      const presented = this.presented.get(key);
      if (presented === undefined) {
        throw new Error(`No revision of ${clip(wanted, 64)} was presented in this session; run ace_eyes action status for the current note, then ack`);
      }
      // The stale branch requires pending to be NEWER than presented: revisions
    // only advance (observed revisions overwrite, acknowledged suppress older).
    if (presented !== value.revision) {
        // Stale view: acknowledge exactly the presented revision and keep the
        // newer unseen revision pending so it re-reports on the next delivery.
        this.s.acknowledged[key] = presented;
        if (this.sent.get(key) === presented) this.sent.delete(key);
        this.inflight = this.sent.size > 0;
        this.persist();
        return { ...value, stale: true };
      }
    }
    this.ack(key, value.revision);
    return { ...value };
  }
  validate(result) {
    if (result?.schema !== "ace.hitl.observation/v1" || !Array.isArray(result.events) || result.events.length > this.s.config.maxEvents)
      throw new Error("Invalid or over-budget HITL observation");
    if (result.settled !== undefined && !Array.isArray(result.settled)) throw new Error("Invalid settlement projection");
    const rows = [...result.events, ...(result.settled || [])];
    if (rows.length > this.s.config.maxEvents) throw new Error("Over-budget projection");
    const keys = new Set();
    for (const event of rows) {
      if (!/^[a-f0-9]{64}$/.test(event.key) || !/^[a-f0-9]{64}$/.test(event.revision) ||
          typeof event.id !== "string" || !/^[a-z0-9_-]{1,64}$/i.test(event.id) || keys.has(event.key)) throw new Error("Invalid event identity");
      keys.add(event.key);
    }
  }
  async tick({ scheduled = false } = {}) {
    if (this.busy === this.generation || this.disposed || !this.s.enabled || this.s.retired || this.s.breaker) return;
    const now = this.now();
    if (!this.s.window || now - this.s.window.start >= 3600000) this.s.window = { start: now, count: 0, wakes: 0 };
    const timerInterval = this.s.config.intervalSeconds * 1000;
    const cadence = Math.ceil(3600000 / (this.s.config.maxObservationsPerHour * timerInterval)) * timerInterval;
    const due = !scheduled || this.s.window.lastAttemptAt === undefined ||
      now - this.s.window.lastAttemptAt >= cadence;
    const acquire = due && this.s.window.count < this.s.config.maxObservationsPerHour;
    const generation = this.generation;
    this.busy = generation;
    let observed = false;
    try {
      if (acquire) {
        this.s.window.count++;
        this.s.window.lastAttemptAt = now;
        this.persist(); // Attempts and allowance survive restart.
        let result;
        try {
          result = await this.observe(this.s.config);
        } catch {
          if (generation === this.generation && !this.disposed) {
            // Reading again is safe. Retain pending work, but do not deliver
            // it against stale evidence. The next scheduled acquisition uses
            // the same cadence and hourly allowance.
            this.s.observationUnavailable = true;
            this.onObservationUnavailable();
            this.persist();
          }
          return;
        }
        if (generation !== this.generation || this.disposed) return;
        try {
          this.validate(result);
        } catch (error) {
          this.s.observationUnavailable = true;
          this.onObservationUnavailable();
          throw error;
        }
        this.s.observationUnavailable = false;
        this.onObserved(result);
        for (const e of result.settled || []) {
          // A restored receipt can describe another revision of this key.
          // Advance an existing ACK only when settling the pending revision.
          const matches = this.s.pending[e.key]?.revision === e.revision;
          if (matches || !Object.hasOwn(this.s.acknowledged, e.key)) this.s.acknowledged[e.key] = e.revision;
          if (matches) delete this.s.pending[e.key];
          if (this.sent.get(e.key) === e.revision) this.sent.delete(e.key);
        }
        if (this.inflight && this.sent.size === 0) this.inflight = false;
        for (const e of result.events) {
          if (this.s.acknowledged[e.key] !== e.revision) {
            const described = describeEvent(e);
            // A presentation binds a key and revision, not the spelling of its ref.
            // Keep pending peers' numbers when an ACK or settlement frees a slot.
            const previous = this.s.pending[e.key];
            const priorRef = previous?.kind === described.kind && typeof previous.ref === "string" ? previous.ref : "";
            // Keep kind:ref unique across pending entries: a colliding second
            // event gets a numbered ref (named in its note) so the kind:id
            // form stays resolvable instead of dead-ending in ambiguity.
            if (described.ref !== undefined) {
              const original = described.ref;
              const suffix = priorRef.startsWith(original + "#")
                ? priorRef.slice(original.length + 1) : "";
              let candidate = /^(?:[2-9]|[1-9]\d+)$/.test(suffix) ? priorRef : original;
              let sequence = 2;
              while (Object.entries(this.s.pending).some(([k, v]) => k !== e.key && (v.ref === candidate || `${v.kind}:${v.ref}` === `${described.kind}:${candidate}`))) {
                candidate = `${original}#${sequence++}`;
              }
              if (candidate !== original) {
                described.note = clip(described.note.replace(original, candidate), MAX_NOTE_CHARS);
                described.ref = candidate;
              }
            } else {
              // An unknown or malformed event shape derives no ref; without one
              // it could never be acknowledged and would only feed the breaker.
              let sequence = 1;
              let candidate = /^event-[1-9]\d*$/.test(priorRef) ? priorRef : undefined;
              while (!candidate || Object.entries(this.s.pending).some(([k, v]) => k !== e.key && (v.ref === candidate || `${v.kind}:${v.ref}` === `event:${candidate}`))) {
                candidate = `event-${sequence++}`;
              }
              described.ref = candidate;
              described.note = clip(`${described.note} — ack id ${candidate}`, MAX_NOTE_CHARS);
            }
            this.s.pending[e.key] = { id: e.id, revision: e.revision, ...described };
            if (["report", "question"].includes(e.type) && typeof e.terminal_receipt === "string" && HEX64.test(e.terminal_receipt))
              this.s.pending[e.key].terminalReceipt = e.terminal_receipt;
          }
        }
        observed = true;
      }
      if (this.s.observationUnavailable) return;
      for (const [name, deadline] of Object.entries(this.s.deadlines)) {
        const { at, operationRevision } = deadline;
        const key = `deadline:${name}`, revision = hash([name, at, operationRevision]);
        if (this.now() >= at && this.s.acknowledged[key] !== revision)
          this.s.pending[key] = { id: name, revision, kind: "deadline", ref: name, note: `deadline:${name} reached` };
      }
      if (Object.keys(this.s.pending).length + Object.keys(this.s.acknowledged).length > this.s.config.maxPending) {
        this.block("retention-budget"); return;
      }
      this.persist();
      const delivery = this.inflight ? this.deliveryStatus() : "accepted";
      if (delivery === "uncertain") {
        this.block("notification-unconfirmed"); return;
      }
      // A settled direct prompt counts as delivery to this target only. It
      // grants no ACK authority and consumes no Eyes wake allowance.
      if (delivery === "accepted") {
        for (const [key, row] of Object.entries(this.s.pending)) {
          if (row.terminalReceipt && this.consumeTerminal(row.terminalReceipt)) this.sent.set(key, row.revision);
        }
        this.inflight = this.sent.size > 0;
      }
      // An accepted turn may deliberately leave work unacknowledged while a
      // source is degraded. A fresh revision must still reach the idle owner.
      const candidates = this.selectDelivery(Object.entries(this.s.pending)
        .filter(([key, value]) => this.sent.get(key) !== value.revision));
      const batch = candidates.slice(0, 20);
      if (delivery === "accepted" && !this.s.breaker && batch.length && this.canDeliver() &&
          this.wakeLimitedUntil() === null) {
        // Retain identities before attempting delivery. A rejected send leaves
        // pending intact; acceptance by Pi is not application acknowledgement.
        this.s.window.wakes = (this.s.window.wakes || 0) + 1;
        this.persist(); // Includes uncertain notification attempts, never token billing.
        this.delivering = true;
        let delivered;
        try { delivered = await this.deliver(batch, candidates.length); } finally { this.delivering = false; }
        if (generation !== this.generation || this.disposed) return;
        if (!delivered) throw new Error("wake delivery refused");
        this.lastDelivery = new Map();
        for (const [key, value] of batch) {
          if (this.s.pending[key]?.revision === value.revision) {
            this.sent.set(key, value.revision);
            this.lastDelivery.set(key, value.revision);
          }
        }
        this.inflight = this.sent.size > 0;
      }
      if (observed && this.s.errors && (!this.inflight || this.deliveryStatus() === "accepted")) { this.s.errors = 0; this.persist(); }
    } catch {
      if (generation !== this.generation || this.disposed) return;
      this.s.errors++; this.persist();
      if (this.s.errors >= this.s.config.maxErrors) this.block("observation-or-delivery-failure");
    } finally { if (this.busy === generation) this.busy = null; }
  }
}
