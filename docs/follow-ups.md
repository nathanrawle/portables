# Workflow follow-ups

## 2. Agent attention queue

[PR #90](https://github.com/nathanrawle/portables/pull/90) implements
[issue #79](https://github.com/nathanrawle/portables/issues/79). See the
[queue guide](taw.md#agent-attention-queue) for setup, controls and limitations,
the [glossary](../GLOSSARY.md) for terminology and the
[signal decision](adr/0001-agent-attention-signals.md) for the event model.

## 4. Safe worktree retirement — follow-up session

Design a cleanup preview that distinguishes merged work from local-only commits,
shows active panes and processes, and estimates reclaimable space. Decide which
actions require separate confirmation, including branch deletion.

Start with [the branch picker's Ctrl-D behaviour](taw.md#picker-modes).
Git can remove a clean worktree containing an ignored file such as `.env`.
Use a disposable fixture to check that cleanup preserves valuable ignored files
while allowing generated artifacts to be reclaimed.

## 5. Machine health and selective repair — follow-up session

Use the [maintenance commands](../README.md#maintenance-commands) to identify
which checks can run without making changes. Design a read-only health report
for missing tools, broken links, local conflicts and missing agent hooks.

Walk through a machine with one broken link and one intentional local override.
The user should be able to preview and repair the link, verify the result and
leave the override untouched without running a full bootstrap.
