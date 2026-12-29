# Mixed project selection

Proposed CLI and agent workflow. Run these examples in an isolated mixed repository with a declared shared contract and a known base.

## See the impact before running anything

`mise exec -- bundle exec ace-test --affected --plan --base <sha>`

The plan lists one Ruby method, two Vitest cases, one Node subtest and one browser scenario. The browser remains deferred. No child runs.

## Verify the combined repair

`mise exec -- bundle exec ace-test --affected --base <sha>`

With no reusable results, four Fast cases run. The report still lists the outstanding browser obligation. A shared consumer reached by two input paths appears once.

## Resume after interruption

`mise exec -- bundle exec ace-test --resume <run>`

Stop after the first validated group. The same recorded base applies even if the local tracking ref has advanced. On unchanged inputs the new attempt cites the completed group and finishes pending work. Change the shared contract first and every affected group must instead run fresh. An unrelated passed package stays untouched.
