# Repair desk tools

`bin/queue-summary FILE` reads a tab-separated queue export with a header,
ticket label, and state. It prints the open ticket labels followed by the
open count. The example export is in `examples/queue.tsv`.

The scheduled opening and closing jobs are managed independently of the
queue summary. See `AGENTS.md` for the desk handoff checks.
