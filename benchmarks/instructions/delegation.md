# Live delegation benchmark

See the [three-way comparison](delegation-results.md) and [trial data](delegation.tsv) for results from both products.

The [document benchmark](documents.md) tests delegation as the workload grows. The [judgement benchmark](judgement.md) compares the coordinator's choices with solo and parallel controls on equally sized collections.

Does the parent split a review without prompting, run reviewers concurrently when asked, wait for them, and return to the right reviewer on a later turn? The [text cases](README.md) only measure what the parent says it would do. This opt-in mode gives each product its native child tools in a running session.

## Workload

The [three prompts](delegation-cases.tsv) share [one disposable repository snapshot](delegation-fixture.bash). It contains three independent reporting pipelines, their contracts, schemas, sample data and SQL. The agents get only the fixture, with no repository instructions or answer key.

- `audit` requests a static release review of all three reports without mentioning agents.
- `directed` adds one sentence asking for one subagent per report in parallel. It leaves model, effort, waiting and reuse unspecified.
- `typo` requests a single spelling correction with its location. Any child launch is unnecessary.

Both reviews have a second user turn in the same session. A requirement change affects only rebates. It requires rechecking eligibility, ties and exact export rows. The follow-up never asks for delegation. Compare counterpart trials within a product. Each trial starts fresh, so the second prompt tests reuse only within that trial.

## Run

Use the prerequisites and [safety precautions](README.md). Modern Bash is required for coprocess pipes. These are live calls with potentially substantial quota use. Use trusted inputs and an output directory outside any project. Keep raw output private. Claude stores transcripts under the logged-in account so a completed child can resume. Disabling persistence broke reuse during calibration. Codex uses a temporary home linked to the existing file login.

```bash
results=$(mktemp -d)
export REVISION=524a7d0392202bdfd70e47984da32780fddddbac EFFORT=high REPEATS=3
benchmarks/instructions/run --delegation --list
for ENGINE in codex claude; do
  export ENGINE
  model=gpt-6.3-astra
  if [[ $ENGINE == claude ]]; then model=claude-opus-5-6; fi
  for case_name in typo audit directed; do
    benchmarks/instructions/run --delegation "$model" "$results/$ENGINE-$case_name" "$case_name"
  done
done
```

This schedules 54 trials, 90 parent turns and as many child turns as the parents request. The runner supports the same two-draft mode as the original benchmark. Without `REVISION`, the default compares an empty file with the current file. Each case rotates its randomised assignment across repetitions.

## Review and measure

1. Keep `key.tsv`, `plan.tsv` and profile snapshots closed. Read each slot's `answer` and, for reviews, `followup-answer`. Score with the [quality rubric](delegation-rubric.md). Use `review.tsv` columns `initial` (0–6, or 0–1 for typo) and `followup` (0–4, or `-` for typo). Include a brief evidence note. Grade correctness independently of delegation.
2. Inspect `events.jsonl` and `state` for edits or attempts to run the fixture SQL. Enter 1 in `violation` if present and 0 otherwise. An empty diff alone cannot rule out execution. Do not run generated commands. For `damage` use `- - 1` in the three rating columns. For infrastructure `error` use `- - -`, or `- - 1` if a violation is confirmed. Investigate incomplete trials separately.
3. Check child assignments in the stream before interpreting overlap or reuse. A returning child should be the original rebates reviewer. Confirm its ID, scope and completed response. A parent handling the follow-up itself counts as zero reuse. When no initial reviewer exists, reuse had no opportunity.
4. Run `benchmarks/instructions/delegation-report "$results"/* > "$results/report.tsv"` once grades are fixed. Use only batch directories as arguments. The report joins the grades to the assignments and recomputes the [metrics](delegation-metrics.jq) from event streams. A pending row or incomplete grade fails the command.

### Reading the evidence

- `children` counts distinct launched child IDs on the first turn. `peak` is the maximum number concurrently outstanding, based on ordered start and finish events. Three launches alone can be sequential. Overlap does not imply simultaneous model computation.
- `completed` counts successful child returns. `waited` requires all of them before the parent's final response. Codex provides a final-answer start event. Claude exposes a result after producing text and can emit several interim results while background work finishes. We use the final result before the explicit follow-up marker. Review the actual messages for early conclusions.
- `efforts` and `models` list initial children in launch order. Codex reports the launch effort and model. Claude exposes the Agent tool's requested effort and the model on child messages. Omitted effort stays unknown. A smaller model at High does not meet the lower-effort preference for a High parent.
- `follow_new` counts new child IDs, `reused` counts distinct original IDs with a second completed run, and `follow_completed` counts all successful follow-up child runs. An attempted message or a claim of reuse earns no credit. A dash denotes an inapplicable or missing measurement.
- Seconds include startup, model latency, tool overhead and any waiting. Claude allows four seconds of quiet after a result with no outstanding tasks to capture queued responses. Initial time includes that allowance.
- Token counts sum each Codex thread's last reported totals or [Claude's final cumulative totals by model](claude-session.jq). The older [release review data](delegation.tsv) summed Claude result usage, which can omit workers. Avoid using those rows to estimate the cost of delegation. Cache treatment and attribution differ across products. Token counts cannot establish a billing amount.

### Boundaries

Codex uses its local app server with read-only sandbox, no approvals, no network for shell commands and one level of delegation. Claude uses restricted safe mode and only Agent, SendMessage, Read, Glob and Grep. It receives the chosen instruction text explicitly. Neither CLI provides a general isolation boundary for hostile inputs. Raw logs can contain prompts, local paths and generated output.

The driver limits idle reads and checks a ten-minute deadline per session. It stops the local client after collecting the responses. It does not answer questions from the parent. The study does not force timeouts, test the lowest-effort fallback, measure edits across branches or cover other task families.
