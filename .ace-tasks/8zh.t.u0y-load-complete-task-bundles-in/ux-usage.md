# Task context in an installed project

Run `ace-nav resolve task://8pp.t.q7w` to print the task path. Run
`ace-bundle task://8pp.t.q7w --output stdio` to read the complete task and its required context.
Use this command only for trusted tasks because ordinary bundle commands execute locally.

If two tasks share the shortcut `q7w`, use the full ID. If the task references a missing file,
restore or correct the named input before continuing. A protected worker must use its prepared context.
