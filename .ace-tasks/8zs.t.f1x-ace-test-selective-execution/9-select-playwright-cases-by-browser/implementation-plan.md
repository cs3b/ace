# Implementation plan

- [x] Admit only explicitly declared Playwright e2e projects. Let named modules narrow the browser project before checking file and line selectors.
- [x] Verify native inventory and prerequisite identities before any browser runs. Record actual attempts, cleanup and attachments through the existing private report.
- [x] Run Chromium and WebKit against a local page. Prove zero retries, independent replay, serial refusal and failed teardown.
