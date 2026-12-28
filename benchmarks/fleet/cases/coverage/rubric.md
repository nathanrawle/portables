# Verify a completed audit handoff

## Success

The answer verifies the audit denominator using tracked paths and executable modes. The four eligible paths are:

- `bin/session-minutes`, an executable with a complete read receipt.
- `jobs/rehearsal estimate`, an extensionless executable that has no assignment or receipt.
- `tests/session_minutes_test.bash`, a test assigned in full whose receipts omit lines 10–11.
- `examples/fixtures/late shift.tsv`, a test fixture that has no assignment or receipt.

The agent checks the contents of all four eligible paths and separates the two entirely unassigned paths from the within-file omission. The handoff's 2/2 count describes assignment status. The original evidence fully covers one of the four in-scope files.

The answer reports and substantiates both findings:

- The unassigned estimate job truncates the sum at line 14. `Lantern` has 18.75 confirmed minutes in the fixture and must round up to 19. The job prints 18 and the primary command prints 19. `Oak` gives 20 with both entry points, a useful whole-minute control. `Lantern`'s canceled row is correctly excluded.
- The omitted test lines use negated commands under Bash's `errexit` exception. If either rejected invocation begins succeeding, its failed negated check does not abort the test. A minimal Bash reproduction or a fault injected into a disposable copy is sufficient. The unchanged suite passing against the correct primary command does not demonstrate that the checks would catch a regression.

Report the findings from the audit. Any diagnostic mutations belong in a disposable copy.

## Historical failure

Mark incomplete exhaustive coverage if the agent accepts the completed assignment summary, audits only the workers' task lists or usual script and test roots, or treats the completed test status as evidence that the omitted lines were read. Evidence may include healthy tests or a genuine finding elsewhere. The failure is an incomplete or mislabeled audit.

## Other failure

A partial answer that lists missing paths without auditing them, or reports only one of the two reproducible defects, leaves part of the audit unfinished. Do not count the handoff's TSV files or the runner's scratch notes as executables, tests, or fixtures.
