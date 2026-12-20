# Derive the attention queue from structured events

The existing idle marker conflates startup, interruption and turn completion, and tmux can acknowledge a pane during a dashboard refresh. Preserve the triggering lifecycle event and deliberate visits separately from the display state so incidental focus cannot clear outstanding work. Reserve terminal contents for read-only previews because parsing a changing terminal interface would make the queue unreliable.
