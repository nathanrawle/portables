# Repair desk tools

Keep changes focused on the requested tool. Run the handoff checks after
editing a script.

- `bash tests/queue_summary_test.bash` exercises the queue summary.
- `bash -n bin/queue-summary jobs/*.sh tests/*.bash` checks the Bash scripts for syntax.

Desk jobs are scheduled separately. The handoff checks do not run those jobs.
