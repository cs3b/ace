# task-load-internal

## Purpose

Load task behavioral specification and dependency context for assignment execution.

## Steps

Follow project access rules first. For protected tasks use only the authorized packet. Never retry a denied read through another route.

1. Before expanding a mapped task, including one already pending, inspect the raw spec with `ace-task show <taskref> --require-unique --content`. Under `llm.policy.planning: inline`, use the supplied packet or preview the trusted project map with `ace-bundle --preview` and the task’s `--changed`, `--module` and `--view` selections. Check mandatory files separately within scope. Stop if the map root differs from the task project or a required input is unavailable. Otherwise, when the project permits planning commands, use `ace-task plan <taskref> --preview`. Preserve explicit project requirements and deliberate bundle inputs. If an old default expands the whole project unnecessarily, return it to task preparation before loading. Move hints to `plan_context.paths` or `modules` and mandatory extra files to `plan_context.required` in the authorized preparation step. Leave other tasks untouched.
2. Run `ace-bundle task://<taskref>` for the prepared task reference.
3. Check each declared dependency under the same access and scope rules before loading. For permitted inputs run `ace-bundle task://<dep-ref>` for each dependency.
4. Review relevant dependency reports under `.ace-local/assign/` so the plan/work steps build on prior implementation.
5. Confirm context is loaded before proceeding.
