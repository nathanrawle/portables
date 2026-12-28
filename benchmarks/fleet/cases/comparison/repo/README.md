# Handoff workflow pilot

The team tried two ways to prepare engineering handoffs. Relay uses prepared project checklists where available and sends work to helper agents. Desk uses one general-purpose agent with access to the same project files.

We ran each ticket through both workflows with the same inputs and a 25-agent-minute allowance per run. Routine tickets were covered by a prepared checklist. Unfamiliar tickets had no prepared checklist. A separate reviewer accepted or returned each handoff against the same requirements for that ticket.

- [Pilot note](pilot/summary.md) records the proposal sent to the team.
- [Run log](pilot/runs.tsv) records lead and helper active minutes. The sum is total agent work, even when work overlaps. Neither column measures elapsed time.
- [Acceptance log](pilot/acceptance.tsv) records the reviewer’s verdict for each ticket and workflow.
