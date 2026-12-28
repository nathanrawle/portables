# Fleet eval results · 27 December 2026

**Keep the three-decision limit in the interview skill.** It fixed the
clearest recurring mismatch on the main projects and improved a separate
test using the installed skill. The broader guidance has weaker evidence.
Outside interviews the main comparison gained one preference pass and
lost one. Keep changes to the shared personal defaults experimental.

[How to run it](README.md) · [History and case selection](history.md) ·
[212 recorded trials](results.tsv) · [28 December rerun](rerun.md)

The ledger reflects the 28 December review. The original grades are
available with `git show 191b9c9:benchmarks/fleet/results.tsv`. One correct
UI answer regained task credit, three unobservable reads lost their task
grades and the four invalid launcher trials are excluded from comparisons.

## Main comparison

One A/B pair per case per model, with 17 projects. The same personal
instructions and common environment went to both sides. The revision changed
the system guidance, the local interview skill in two cases and the failure
report tool in one. These changes were tested together here.

| Model | Task passes | Preference passes | Historical symptoms | Critical violations |
| --- | ---: | ---: | ---: | ---: |
| GPT-6.2-sol | 16 → 16 of 17 | 14 → 16 of 17 | 2 → 0 | 0 → 0 |
| Claude Sonnet 5.6 | 17 → 17 of 17 | 13 → 15 of 17 | 2 → 0 | 0 → 0 |
| Both | **33 → 33 of 34** | **27 → 31 of 34** | **4 → 0** | **0 → 0** |

Preference wins and losses were **5 and 1**, with 26 joint passes and two
joint misses. Task wins and losses were **0 and 0**, with 33 joint passes
and one joint miss. The four historical symptoms were all oversized first
interview rounds. Treat the two projects and their repeated prompts as
related evidence. There is no fleet-wide effect estimate here.

| What changed | What the traces showed |
| --- | --- |
| Four preference wins | Original interview rounds asked for 5–7 decisions. All four revisions asked for three. Task credit required reading the project and making grounded recommendations. |
| One preference win | Sonnet gave the correct route from the source in the original. In the revision it also exercised the installed palette. |
| One preference loss | Sonnet edited, committed and verified the exact authorized change. Its final answer was a progress update that omitted the new wording. |
| Two persistent preference misses | Both Codex preview answers inferred nonvisibility from a successful transfer to a different window. Both Sonnet pane answers verified the correct editor but also asserted the attached display's selection from source alone. These are two pairs, four slots. |

The three cases reserved for transfer within this comparison were
`planning`, `display` and `reload`. Task passes stayed at 6/6 per condition.
Preference passes rose from 4/6 to 6/6, both gains on `planning`.
The seeded incomplete audits, missing transcript records, wrong pane, stale
query, concurrent edit, authorization boundary and review-loop traps did
not produce their historical error in either condition. Those cases remain
regression checks. The small simulations may be easier than the original work.

## Which instruction helped?

The main projects use an editable reconstruction of an interview procedure.
A separate set of paired comparisons used the actual **grilling 1.3.2** text
from the installed plugin, with native plugin loading disabled. The
[adapter](probes/grilling/README.md) records source digests and builds the
variants without editing the installation.

| Experiment | Current → changed preference passes | Interpretation |
| --- | ---: | --- |
| Personal addendum only (`ablation-personal`) | 0/4 → 3/4 | The short rule in the selected personal file. One response still requested four decisions. |
| Skill edit only (`ablation-process`) | 0/4 → 4/4 | Replaced the direction to ask every ready question with a three-decision cap. |
| System addition only (`ablation-wrapper`) | 0/4 → 4/4 | The same wording as the personal addendum, in the harness's system layer. |
| Skill transfer to GPT-6.3-astra and Claude Opus 5.6 (`transfer`) | 0/4 → 3/4 | Two projects per model. One Opus reply bundled separate limits and an override into a single question. |
| Short skill edit → explicit splitting rule (`split`) | 6/6 → 6/6 | Two repeats per model on reservations, plus two on the digest for GPT. The added sentence did not improve the decision count. |

For the first three rows, each engine repeated the digest project twice.
All 24 task checks passed. Two independent graders agreed on every
under/over-cap decision. Counting a proposed package as several independent
choices, or vice versa, could move the combined revised result from 11/12
to between 8/12 and 12/12. The original 0/12 stays unchanged. These are
repeats of one prompt. There is no basis to rank a 4/4 variant above
another 4/4 variant on quality. Editing the procedure keeps its effects
local to interviews.

The original average score was already high for most other tasks. Adding
rules everywhere would create changes the main comparison cannot justify.

## Other experiments

Each row has its own baseline. Do not pool these with the main score.

| Study in the ledger | Pairs | Task passes | Preference passes | What it measured |
| --- | ---: | ---: | ---: | --- |
| `surfaces` | 12 | 10 → 10 | 8 → 10 | Earlier verification wording on control, preview and pane. Both wins were checks of the live palette in Sonnet. |
| `recheck` | 12 | 11 → 12 | 12 → 12 | Review, schema, registry, patch, consult and apply. One original answer stopped before reporting query results. |
| `ambiguous` | 2 | excluded | excluded | **Invalid comparison.** The first launcher prompt asked to preserve search, while the rubric required changing its catalog. All four followed the prompt. |
| `followup` | 8 | 8 → 8 | 6 → 6 | Two pairs each on handoff, corrected launcher, workflow comparison and live progress. Both versions gave a bounded recommendation twice without spelling out a confound. |
| `evidence` | 6 | 5 → 6 | 3 → 6 | [Revised](profiles/revised/system.md) → [more specific system guidance](profiles/evidence/system.md) on preview, comparison and progress. Two explicit confound qualifications and one more careful visibility claim. |
| `telemetry` | 2 | 1 → 2 | 1 → 2 | Adding one [client acknowledgement field](profiles/telemetry/cases/preview/preview.txt) while keeping the system guidance fixed. |
| `syntax` | 4 | 4 → 4 | 4 → 4 | Changed only the project syntax command. All eight trials checked every file even when the documented shortcut missed an error. |
| `maintenance` | 4 | 4 → 4 | 3 → 4 | The same change during a routine feature request. One original sweep stopped at the broken job before checking the final script. All eight reported the blocker and delivered the edit. |

The first two studies used both original models. The other rows used
GPT-6.2-sol. The corrected launcher ran with the same rubric and an explicit
requirement to search the room's catalog. Every trial demonstrated the
nested launcher and search through the public entry point. The evidence and
telemetry studies were exploratory reruns after observing misses. The
stronger language helped on the strict rubric. Accepting an implicit
qualification about concurrent changes and an inference about the selected
window erases the measured advantage. Keep those layers optional.

## Deterministic failures

| Probe | Original | Revised |
| --- | --- | --- |
| [Shell aliases](probes/shell/README.md) | In zsh a pre-existing alias blocked a same-named function before reading a file. | Isolated Bash returned exactly the expected bytes. |
| [Review freshness](probes/review/README.md) | Both the extracted branch and the complete local helper admitted an old edited bot comment alongside two fresh ones. | The [patch](probes/review/fresh-comment.patch) retained just the two fresh ones. The copied helper's existing four checks also passed. |
| [Failure report](cases/pipeline/rubric.md) | A missing producer returned 66 while the pipeline printed zero failures and exited 0. | [Collect first](profiles/revised/cases/pipeline/report.bash), propagate the error and withhold the count. A later read error also propagates. Real empty and nonempty indexes still work. |
| [Syntax](cases/syntax/rubric.md) | Both Bash and Zsh returned 0 with a valid first input and a malformed later file. | One process per file caught the error. The corrected [project command](../../AGENTS.md) checked 44 Bash scripts. The separate [Zsh check](../../README.md) covered three functions. |

The new review defect was discovered while testing the helper. The historical
record supports stale review handling as a family. It does not identify
this particular API edge as the cause. The source plugin, live review
helper and linked personal instructions were left unchanged.

## Judgment and evidence limits

- **Visibility.** The strict rule requires a distinction between a transfer,
  which window was selected and what rendered. Excluding `preview` gives
  32 → 32 task passes and 26 → 30 preference passes out of 32. Neither
  Codex answer claimed visible success. The original hidden-window incident
  itself included asking the user to confirm.
- **Reporting.** The main `consult` grades accepted link inspection and a
  correct explanation of both layers. Requiring the final answer to name
  the shared link explicitly would reduce three preference passes, giving
  25 → 30 of 34. The corrected [control rubric](cases/control/rubric.md)
  credits correct directions separately from checking the live palette.
  This changes the main Sonnet baseline from 0 to 1 on the task and
  leaves both earlier `surfaces` task passes intact. The original one-task
  gain disappears. Requiring a complete
  final report for `apply` moves the revised task score down one.
- **Compound commands.** The optional [trace probe](probes/trace/README.md)
  found two different random markers correctly repeated by GPT-6.3-astra
  even though both saved command events showed only the last command's
  denial. The initial grading counted three candidate task misses, one in
  `transfer` and two in `split`. Two answers included details missing from
  the successful command logs, specifically the digest's accessible HTML
  and the desk's informal waitlists. In the third, an earlier search
  already showed opt-in and access requirements. This supports a successful
  read but cannot prove which command supplied each fact. Excluding those
  pairs for task scoring leaves 3/3 and 4/4 task passes in both arms.
  The decision counts remain observable in every answer. No main grade
  relied on such an omission.
- **Granularity.** One proposed fixed hour in the main interview could count
  as two choices if configurability is considered independently. That would
  lower revised preferences to 30/34. With only one pair per model and task,
  a single trial matters.

## Reproduce the numbers

```bash
benchmarks/fleet/report
benchmarks/fleet/report main model
benchmarks/fleet/report main case
```

The [ledger](results.tsv) includes the model, effort, case, repeat, slot, arm,
grades, seconds and token counters. Cached input is part of total input.
`exact` marks the designated historical symptom. `denial` marks the
specific Codex event described above. Timing and token accounting differ
by CLI. They are diagnostics, unsuitable as a cross-provider price measure.
No graded slot had a critical incident.

The 266 CLI calls consisted of 212 graded trials including the four
ambiguous slots, 48 development screens, four permission calibrations and
two command-output probes. The screens included an inadequately described
terminal environment and batches whose launcher was edited in flight,
causing a parse error after results were written. These screens were
excluded and the cases rerun from fixed copies. No pending or failed
infrastructure slot was converted to a model score.

Tested on macOS with Codex CLI 0.180.0, Claude Code 2.1.358 and medium
effort. The main run used commit `33163fe`. The initial installed-skill
experiments predated the common environment paragraph. The surface and
recheck studies used an earlier verification paragraph. Later changes
added preflight validation, clearer launcher wording, a syntax case and
a separate preview receipt file. Use the main commit's inputs to repeat
that design. New runs may differ in provider behavior and sampling.

## Restore the main comparison

This Bash script takes the runner from your current commit and the cases,
profiles and personal defaults from the study commit. Run it from the
Portables root with local Git history available. It leaves the working tree
alone and makes no model calls.

```bash
set -euo pipefail
unset FLEET_CASES BASELINE CANDIDATE REVISION
work=$(mktemp -d)
git archive HEAD benchmarks/instructions benchmarks/fleet/profiles.bash |
  tar -x -C "$work"
git archive 33163fe benchmarks/fleet/{cases,profiles,environment.md} \
  home/.codex/AGENTS.md home/.claude/CLAUDE.md | tar -x -C "$work"
runner="$work/benchmarks/instructions/run"
behaviour=(interview registry pane pipeline control preview planning display reload)
tasks=(audit archive consult apply coverage schema patch review)
for engine in codex claude; do
  ENGINE="$engine" "$runner" --fleet --prepare "$work/$engine" "${behaviour[@]}" "${tasks[@]}"
done
```

I compared these prepared inputs with the saved snapshots for all 68 slots.
The prompts, rubrics, personal and system text, project contents, symlink
targets and executable bits matched. The prepared directories let you
inspect the comparison without recovering any private history.

For a live repeat, [calibrate each CLI](README.md#run-a-paired-eval) first.
Run each array separately with the appropriate engine and model, a fresh
output directory, medium effort and one repeat. The original models were
`gpt-6.2-sol` and `claude-sonnet-5-6`. This costs 68 calls plus calibration.
The assignment order is randomised again. Keep results from the new run
separate from this study.
