# Workflow follow-ups

## 2. Agent attention queue — grill with docs

Start the design session with [agent status hooks](taw.md#agent-status-hooks),
[the Ghostty dashboard](taw.md#ghostty-agent-dashboard) and the
[existing Workmux shortcuts](../home/.config/tmux/tmux.conf#L72).

The goal is one shortcut to reach the agent most in need of attention and an
easy way back to the previous pane. Resolve these questions before implementation.

- What counts as outstanding when focus acknowledges a prompt but the agent
  may still be waiting for an answer?
- How should permission requests, questions and completed work be ordered?
  What clears each item, and which events can Codex and Claude reliably report?
- Can the existing dashboard or Workmux handle navigation? How should linked
  views of the same pane be deduplicated?

Record the agreed behaviour in the taw docs, including an example with two
waiting agents and one completed task.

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
