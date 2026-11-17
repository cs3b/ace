# Implementation plan — wo4

Captain-authorized execution, sole Codex; no extra model for planning.

1. Move reusable JavaScript domain/watch modules into the gem runtime payload;
   extract source-owner operations; keep their existing deterministic coverage.
2. Add installed ace-watch Ruby CLI and one private actor state owner with OS
   transaction locks, atomic checkpoint writes, and separate runner exclusion.
   Invoke the existing Node domain algorithms, not a parallel Ruby Eyes engine.
3. Expose all Eyes/subscription/delivery operations. Persist exact revisions and
   per-target delivery/presentation separately; preserve uncertain delivery.
4. Add foreground/attached runner using existing watch/timer/ask ports. Serialize
   mutations through the same CLI/owner; state file reads only reconcile handles.
5. Replace projected Pi runtime with a CLI adapter and read-only actor binding;
   preserve needed gem/session compatibility, update readiness consumers/owner map.
6. Test actual subprocess CLI with controlled source-owner fixtures, concurrency,
   resume, real file/timer events and adapter boundaries through ace-test.
7. Commit scoped product/task changes, prepare PR for the host-arranged independent
   verdict. No self-approval, release or host install before that gate.

Primary risk: an active scheduler overwrites concurrent ACK/state or terminal
inspection suppresses model delivery. Mitigation: a single transactional owner,
separate targets, explicit revision tokens and executable race/uncertainty tests.

Existing immutable release remains 0.5.0. Candidate code is not an operational
runtime replacement; tests run via installed ace-test against candidate sources.
New versions/publication/install and real installed proof remain phase c.
