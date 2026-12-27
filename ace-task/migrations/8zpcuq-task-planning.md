---
id: ace-task.task-planning
revision: 2
after: [ace-bundle.module-context]
introduced_in: "0.43.0"
published_in: "0.43.1"
title: Verify required planning context before choosing a planner
---

For an authorized mapped task, inspect the raw spec before expanding legacy bundles. During preparation only, move incidental scope hints to plan_context.paths or plan_context.modules and mandatory extra files to plan_context.required. Keep deliberate bundle inputs and full-project requests. Leave the backlog unchanged.

Under `llm.policy.planning: inline`, stay in the same session and never run a planning command or delegate planning. Use the authorized packet or `ace-bundle --preview` with the selected paths, modules and view. Verify required files separately. Retain the approved plan and independent review.

Only when the project permits planning commands, try `ace-task plan REF --preview` on a real task and relevant prerequisites. Check explicit task bundles separately. Preview lists requirements without loading contents. Verify actual required files, reusing current reads. Inspect command authority before `ace-task plan REF --context` for missing mapped context. It can execute section commands and does not expand the task bundle. Stop on missing requirements, preview failure or root mismatch.

Keep protected workers within their packet. Without a map follow project onboarding. Let the lead plan inline or delegate within project rules. Bare `ace-task plan REF` can invoke a model. Retain independent review.
