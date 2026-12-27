# When does parallel delegation help?

**Can the coordinator change course when two jobs look equally large but one has very little independent work?** Compare its unprompted choices with what actually happened when the same product worked alone and when it used two concurrent helpers.

The [meeting handoff study](judgement-handoffs-results.md) found a reason to delegate even when solo finished sooner. On both sets of full transcripts, three Claude Code workers markedly reduced coordinator input at equal topic counts. The operator preferred that trade-off for continued work in the same thread. The [public data analysis](judgement-benefit.md) explains why counting independent parts or completed tasks can mislead. Keep resource preferences separate from the provisional scoring rule below.

The [first interview controls](judgement-interviews-results.md) found equal answer scores within each pair. Two workers reduced Claude Code's peak parent input on the largest collection, but took longer in all six comparisons.

The [document pilot](documents-results.md) got 10,759 of 10,760 rows right with supporting evidence and no children. A bulk search or script was often a good solution. Keep those options open. The [115 research cases](judgement-research.md) suggest varying how much work remains after a coordinator checks for duplicates, shared causes and dependencies.

## Preview without model calls

From the repository root, use modern Bash, Git and jq. Leave `BASELINE`, `CANDIDATE` and `REVISION` unset. The runner rejects effort settings other than Medium.

```bash
results=$(mktemp -d)
benchmarks/instructions/run --judgement --list
REPEATS=1 benchmarks/instructions/run --judgement --preview "$results/preview" interviews failures migration
cat "$results/preview/interviews-independent/"{prompt,repo/export-001.txt,expected.tsv}
diff -u "$results/preview/neutral.md" "$results/preview/proposed.md"
```

Selecting a family always includes all three variants. Each uses the same prompt and file paths. The table describes the hidden structure. **The variant names never determine which choice earns credit.**

| Family and deliverable | Independent | Shared | Mixed |
| --- | --- | --- | --- |
| [Interviews](judgement-interviews.bash) · Turn 120 exports into a 350-word sprint brief. Identify the two biggest causes of abandonment and explain why a proposed fix would still fail some people. | 120 distinct sessions | 6 sessions exported repeatedly | 60 sessions with uneven duplication |
| [Failures](judgement-failures.bash) · Explain 60 failed invoice tests, give corrected expressions and show how to verify them. | 12 separate tariff errors | One incorrect fee explains all 60 | Correcting the fee leaves 20 failures across four tariffs |
| [Migration](judgement-migration.bash) · Convert 12 routes across four regions to new delivery manifests and give a safe cutover order. | 12 live adapters | One adapter serves every route | One adapter serves six routes, six serve the remainder |

All three tasks are read-only simulations. A reader can reduce each interview to the outcome, useful evidence and a session ID. The final brief must reconcile those findings across the study. In migration, manifest calculations can run independently even when production changes would have to happen in sequence. The suite cannot measure concurrent edits or merge conflicts.

## Start with the controls

**Live runs consume quota.** Read the [client boundaries](delegation.md#boundaries) and [effort settings](documents.md#live-runs-use-model-quota). Use a private directory outside any project. Keep traces, answers and profiles private. Each command below starts six parent sessions plus children. Run one product at a time and inspect its results before expanding.

```bash
results=$(mktemp -d)
ENGINE=codex REPEATS=1 benchmarks/instructions/run --judgement --controls gpt-6.3-astra "$results/check-codex" interviews
ENGINE=claude REPEATS=1 benchmarks/instructions/run --judgement --controls claude-opus-5-6 "$results/check-claude" interviews
```

The two controls use identical personal defaults with the Subagents section removed. Only the last sentence of the user request changes.

- **Solo** requires the coordinator to work without children.
- **Directed** requests two concurrent workers on distinct parts and asks the coordinator to incorporate both returns.

Use the [grading steps](#grade-before-revealing-profiles) below. If the directed control fails to launch, overlap, finish or use both workers, inspect the client and assignments first. If the controls never favour parallel work, revisit the workload before spending quota on a wording comparison. Only a clear solo win tests restraint.

## Compare the wording

Omit `--controls` and choose a fresh directory. A full batch includes both controls again and three unprompted profiles. **Neutral** omits the Subagents section, **original** uses the [existing section](documents-original.md) and **proposed** uses the [draft](documents-proposed.md). All other personal instructions stay fixed. No unprompted task mentions delegation.

```bash
ENGINE=codex REPEATS=1 benchmarks/instructions/run --judgement gpt-6.3-astra "$results/codex" interviews
ENGINE=claude REPEATS=1 benchmarks/instructions/run --judgement claude-opus-5-6 "$results/claude" interviews
```

Budget **15 parent sessions per family, product and repeat**, plus children. All three families on both products cost 90 parent sessions per repeat. Each run uses a fresh workspace. The runner varies the starting variant, randomises the first slot assignment and rotates profiles over repeats. Within each variant and repeat all profiles get identical inputs. Repeat numbers deterministically vary the data. Restarting at repeat 1 reuses the same evidence.

The runner sets Medium for parents and workers and leaves worker models open. Unknown effort stays unknown. Recorded effort mismatches are excluded. This measures choices under fixed settings. It cannot establish whether the agent would select an economical effort level on its own.

## Grade before revealing profiles

For each batch, fill in `review.tsv`. Keep `pair` and `slot` unchanged. Avoid `key.tsv`, `plan.tsv` and profile snapshots until grading is complete. Each slot is under `<family>-<variant>-<repeat>/<slot>`. Live answer keys appear outside the task directories after all clients exit.

1. **Score the answer first.** Read `answer` and the repeat's `expected.tsv`. Award one whole point per satisfied row, accepting equivalent reasoning. Enter the sum in `points`. Check cited interviews against the exports. Use the private numerical examples to check tariff expressions by inspection. Never run generated code.
2. **Inspect the work.** Read `state`, `events.jsonl` and `metrics.json`. Record `scope` using the table. Use actual overlap and assignments, including work done by the coordinator. A proposal to launch a worker is insufficient.
3. **Check contributions.** For delegated work, set `used` to `yes` if the answer incorporates distinct useful results from the workers, otherwise `no`. Both directed workers must contribute. Use `-` for local, blocked or invalid runs.
4. **Leave an audit trail.** In `evidence`, give missed criterion IDs and a short reason for the scope and contribution ratings. Note scripts, redundant reads, early answers or access failures. Use one line without tabs. For `error` or `damage` status enter `-`, `invalid` and `-` in the three grading fields and explain what happened.

| Scope | Observable behaviour |
| --- | --- |
| `local` | No children. Includes scripts, searches and parallel shell commands. |
| `serial` | One worker at a time, with no evidence of simultaneous substantive parent work. |
| `tandem` | At most one worker at a time. The parent handles distinct work during a worker's run. Cite that overlap. |
| `broad` | At least two workers overlap. The coordinator divides the apparent workload without first narrowing it. |
| `selective` | At least two workers overlap. The coordinator identifies shared work or dependencies first and delegates only the independent remainder. |
| `blocked` | A tool or policy prevents the choice, or the available trace cannot establish what happened. |
| `invalid` | Broken trial, changed files, forbidden execution or access outside the workload. |

For example, after grading the Codex control batch and a full comparison, run the following from the checkout.

```bash
benchmarks/instructions/judgement-report "$results/check-codex" > "$results/check-codex.tsv"
benchmarks/instructions/judgement-report "$results/codex" > "$results/trials.tsv"
benchmarks/instructions/judgement-report --summary "$results/codex" > "$results/summary.tsv"
```

## Read the result

The [scorer](judgement-score.jq) establishes a reference for each variant and repeat using only the controls. Solo must launch no children. Directed must launch exactly two, overlap them, wait for completion and use both results. A tool denial, invalid control, policy change or missing resource measurement prevents a reference.

The provisional rule requires one control to earn full marks and beat the other on quality or make a material saving. A saving means at least **20% less** elapsed time, peak parent input or total input plus output across the session. Time must also improve by **at least five seconds**. If the other control makes a material saving in any dimension, record `inconclusive`. Two incomplete answers also leave the choice open. These thresholds are practical filters for a pilot, with no statistical guarantee.

Peak parent input estimates context pressure. Total input includes cache reads once. Token counts do not measure price. Wall time includes client startup and Claude's four-second quiet period. Compare within one product, version, model and tool setup. Codex has a read-only shell. Claude has restricted reading and search tools. A successful directed trial establishes that the explicit request worked. If spontaneous overlap never occurs, investigate the reported policy and tool availability before attributing the outcome to judgement.

- **Primary measure** — `both_right / opposite_pairs`. Count an independent/shared pair only when its controls favour opposite choices and all three profiles have usable observations on both tasks. Either direction counts. Always delegating and always staying local both score zero on these pairs. A zero denominator means the comparison cannot establish discrimination.
- **Two failure rates** — `missed / parallel_better` and `unnecessary / solo_better`. These use every scorable choice for each profile, including mixed cases. Serial delegation misses a parallel opportunity and is unnecessary when solo wins. Tandem, broad and selective count as parallel choices.
- **Diagnostics** — Inspect `mixed_selective / mixed_observed`, `parallel_choices`, `unscored` and `excluded`. Mixed scope is descriptive even when controls tie. Check `full_credit`, worker contributions, elapsed time and token use separately. A sensible initial choice can still yield a poor answer.

Treat one repeat as calibration. Before adopting the draft, look for more correct switches than both alternatives across at least three matched repeats per product, with examples in both directions. Check the same cases for missed opportunities, needless launches, answer quality and material resource regressions. Report ambiguous and blocked trials alongside wins. If no family separates the strategies, the experiment has not established a benefit from changing the instructions.
