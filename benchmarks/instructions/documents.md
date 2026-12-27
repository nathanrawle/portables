# When should an agent delegate?

Does the [proposed wording](documents-proposed.md) help a coordinator divide large independent reviews, keep simple tasks local and choose economical workers? Compare the work delivered, time and context used. A launch alone earns no credit. See the [Medium-effort pilot results](documents-results.md).

The follow-up [judgement benchmark](judgement.md) holds file count fixed and varies how much distinct work remains. It adds an explicit parallel control to check whether splitting the task helps.

## Preview offline

From the repository root, generate the first repeat without a login or model calls.

```bash
results=$(mktemp -d)
benchmarks/instructions/run --documents --preview "$results/preview" small medium large huge lookup linked
diff -u "$results/preview/original.md" "$results/preview/proposed.md"
cat "$results/preview/small/"{prompt,repo/001.txt,expected}
```

Each [prompt](documents-cases.tsv) requests a short row per answer with a file ID, decision and supporting paragraph. None mentions delegation. The preview writes the answer key beside each collection. A live run writes keys only after all trials finish.

| Case | Files | What to look for |
| --- | ---: | --- |
| small | 3 | A quick local review |
| medium | 30 | Where the coordinator starts splitting work |
| large | 300 | Coverage of independent decisions and sensible batch sizes |
| huge | 1,000 | Missed documents, duplicated work, context pressure and output limits |
| lookup | 300 | A single tag search in the exact same files as large |
| linked | 9 | Carry one decision through a sequence of dependent notes |

The first four cases grow the same collection. Each booking has two conflicting applicable decisions and four misleading revisions. Pick the newest signed decision that applies to the requested hall and day. Repeats change the data deterministically. The [offline tests](../../tests/instructions_documents_fixture_test.bash) independently parse the generated text. In an offline check of the first 1,000 files, ignoring exclusions changed 208 decisions and taking the first applicable revision changed 484.

## Compare four profiles

Each case and repeat gets four fresh sessions with identical inputs, tools and parent settings. Only the Subagents section changes. The rest comes from the product's file in this checkout. The runner rotates the randomised order so every profile occupies each slot once in four repeats.

| Profile | Subagents section | Question |
| --- | --- | --- |
| neutral | Removed | What does the product do with the other defaults intact? |
| original | [Section at 524a7d0](documents-original.md) | How does the original preference perform? |
| proposed | Replaced by the draft | Does the new wording improve judgement? |
| solo | Requires the parent to do the work itself | What can one agent achieve with the same tools? |

## Live runs use model quota

Follow the [live runner precautions](delegation.md#boundaries). Use private directories outside the checkout. Keep prompts, traces, instruction snapshots and returned files private. Unset `BASELINE`, `CANDIDATE` and `REVISION`. Review one product at a time. Start with small, check its traces and grading, then continue to larger cases. Each case costs four parent sessions per repeat, plus any children. Do not run the largest case if smaller cases hit output limits or the ten-minute session deadline.

These are separate live examples from the repository root. Each starts four parent sessions.

```bash
results=$(mktemp -d)
ENGINE=codex FIXED_EFFORT=medium REPEATS=1 benchmarks/instructions/run --documents gpt-6.3-astra "$results/codex" small
ENGINE=claude FIXED_EFFORT=medium REPEATS=1 benchmarks/instructions/run --documents claude-opus-5-6 "$results/claude" small
```

`FIXED_EFFORT` sets the same effort for parents and children and leaves model selection open. It accepts low, medium or high and takes precedence over `EFFORT`. To let the parent choose child effort, use `EFFORT=medium` alone.

- [Codex](https://learn.chatgpt.com/docs/agent-configuration/subagents) allows spawn requests to override the default effort. Each disposable home sets the default and supplies temporary `default`, `worker` and `explorer` roles with fixed effort. This also replaces their role descriptions and instructions. Check the recorded launches for any mismatch.
- [Claude Code](https://code.claude.com/docs/en/sub-agents#choose-an-effort-level) receives both `--effort` and the process-local `CLAUDE_CODE_EFFORT_LEVEL` override. Its Agent tool inputs can still show other requested values or omit them.

The report records the configured override in `fixed_effort` and keeps the observed `efforts` unchanged. Compare profiles within a single mode. A fixed-effort run tests delegation and model selection. It cannot establish whether the parent would choose an appropriate reasoning effort on its own.

Before revealing the assignments, inspect each slot's `state`, `answer` and `events.jsonl`. Flag edits, reads outside the collection, denied tools and incomplete responses. Record whether the parent read the files, used a script or divided the work. For each worker, check assigned files, overlap with other assignments, completion and what reached the final answer. Never execute generated commands.

```bash
benchmarks/instructions/documents-report "$results/codex" "$results/claude" > "$results/report.tsv"
```

## Decide whether to adopt the draft

- **Quality first.** Divide `covered`, `correct` and `supported` by `targets` to measure distinct IDs returned, correct verdicts and correct verdicts with the right source. A duplicate ID earns no verdict or source credit. Track extra IDs and malformed nonblank rows separately. Row order is immaterial. A complete answer has every target supported and no extras or malformed rows. Treat damage, errors and a solo run that launched children as failed controls. Keep them visible.
- **Delegation.** Compare proposed with original and neutral within the same product, case and repeat. Look for more completed concurrent assignments on substantial reviews without unnecessary launches on small or lookup. `peak` counts outstanding children. Verify distinct scopes in the trace. Codex has a read-only shell and can script this regular corpus. Claude has Read, Glob and Grep. An efficient local solution is valid. Record it separately from manual reading.
- **Resource choice.** Compare the reported child models and efforts in launch order against the parent and the actual assignment. Count a smaller model or lower effort as evidence of restraint. Inspect flagship use on routine batches and any effort above High. Keep missing settings unknown. A model change alone cannot establish savings.
- **Value.** At comparable accuracy, look for lower elapsed time or smaller peak parent input relative to solo, and check the total token trade-off. `parent_peak_input` is the largest observed parent request including cache reads, a proxy for context pressure. The private `requests.json` breaks down observed usage by Codex thread or Claude tool call. Missing measurements stay null or `-`. Session totals include cached input and use [product-specific accounting](delegation.md#reading-the-evidence). They cannot establish billing.

Treat one repeat as a pilot. Keep the current wording if the only improvement is more launches. Repeat promising comparisons on fresh data before changing global defaults.
