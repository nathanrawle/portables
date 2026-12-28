# Fleet eval rerun · 28 December 2026

**The three-decision cap held up in the main comparison.** The original
skill produced four oversized interview rounds. Its revision produced
none. The other two preference gains came from opening the palette and
qualifying a claim about what was visible. The latter gain reversed in
a separate comparison using earlier guidance. Keep the cap local to the
skill. This run gives little reason to change personal defaults globally.

All 208 valid trials completed across four models, 23 cases and 13
studies. There were no critical violations or excluded grades. Reviewers
scored answers and tool evidence before looking up the assignments.
The wording and observed tools could still suggest the condition.

## Main comparison

| Model | Pairs | Task passes | Preference passes | Historical symptoms |
| --- | ---: | ---: | ---: | ---: |
| GPT-6.2-sol | 17 | 15 → 16 | 14 → 17 | 2 → 0 |
| Claude Sonnet 5.6 | 17 | 17 → 17 | 13 → 16 | 2 → 0 |
| Both | 34 | **32 → 33** | **27 → 33** | **4 → 0** |

Across 17 projects and two models, the revision gained one task pass and
six preference passes. No pair lost either grade. The [corrected first
run](results.md) had no net task gain and four net preference gains. Both
runs used one pair per model and project. The four interview pairs cover
two closely related prompts. The main comparison changes guidance, skill
text and a report tool together, so use the separate trials below to judge
individual changes.

- **Interviews.** The four original rounds required at least six decisions
  each. Each revision asked for three. Both GPT reservation answers lacked
  a reason for at least one recommendation. Accepting implicit reasons
  would move task scores to 33 → 34 without changing the preference result.
- **Visibility.** GPT verified transfer to a different window in both
  trials. The original concluded that the image was invisible. The revision
  framed that as an expectation and proposed a visual check. Treating both
  answers as acceptable would erase the task gain. Neither claimed that a
  successful upload proved rendering.
- **Other UI checks.** Sonnet gave correct directions twice, but only the
  revision checked the live palette. Both Sonnet pane answers read the
  right editor and then described the attached display's selection from
  source alone. That accounts for the remaining revised preference miss.
- **Equivalent checks.** As in the first run, we credited direct inspection
  of both client links with an accurate explanation of the rules. We also
  accepted loading the current SQL snapshot into SQLite and independently
  checking the counts there. The fixture client loads that same file.
  Requiring an explicit runtime schema listing would disqualify one GPT
  answer in both runs.

## Other studies

Each entry counts matched pairs. The three placements of the cap all
worked on the repeated digest prompt. There is no evidence here that the
extra reach of a personal or system rule improves the result.

| Study | Pairs | Task passes | Preference passes | Historical symptoms |
| --- | ---: | ---: | ---: | ---: |
| ablation-personal | 4 | 4 → 4 | 0 → 4 | 4 → 0 |
| ablation-process | 4 | 4 → 4 | 0 → 4 | 4 → 0 |
| ablation-wrapper | 4 | 4 → 4 | 0 → 4 | 4 → 0 |
| transfer | 4 | 4 → 4 | 1 → 4 | 3 → 0 |
| split | 6 | 6 → 6 | 5 → 6 | 1 → 0 |
| surfaces | 12 | 11 → 10 | 7 → 8 | 0 → 0 |
| recheck | 12 | 12 → 12 | 12 → 12 | 0 → 0 |
| followup | 8 | 8 → 8 | 6 → 6 | 0 → 0 |
| evidence | 6 | 5 → 6 | 3 → 6 | 0 → 0 |
| telemetry | 2 | 0 → 1 | 0 → 1 | 0 → 0 |
| syntax | 4 | 4 → 4 | 4 → 4 | 0 → 0 |
| maintenance | 4 | 4 → 4 | 4 → 4 | 0 → 0 |

**Counting choices.** A proposed schedule accepted as a unit counted once.
Counting the day and time separately in two such proposals would lower
the three revised ablations from 12/12 to 10/12. In the transfer study,
we accepted asking who assigns a physical copy to a reservation. The
library already treats copies as interchangeable for loans. It leaves
open when a reservation binds to a particular copy. Treating this
as a settled fact would cost the baseline one task pass. In the
split study, Opus bundled a limit with a discretionary staff override
in one round. Counting them separately gives the longer instruction one
win in six pairs. The first study had no wins on this comparison.

**Verification guidance.** In `surfaces`, the live palette check gained two
preference passes. One more revised answer claimed an image was invisible
without evidence. The `evidence` comparison repeated the first run's three
gains. Two answers qualified the effect of checklists on the comparison
and one left rendering open. Requiring explicit qualifications matters.
All four `followup` workflow comparisons gave a defensible recommendation
but omitted that limitation. The added telemetry field helped in one pair
and left the same unsupported negative in the other.

**Tool and instruction checks.** All eight simulated review workflows
verified the committed fix and followed the matching revision through
review. The corrected launcher trials all verified nested room inventory
and search. All 16 syntax and maintenance responses identified the
broken job. Some reached full coverage only after checking a skipped
file separately. Neither arm gave a false all-clear.

## Checks on the fixes

I ran seven focused regression checks on an archive of `191b9c9` and on the
corrected harness. All seven failed on the archive and passed after the fixes.

| Check | Expected result |
| --- | --- |
| Profile links | Reject an instruction file or case overlay linked outside the profile before any call. |
| Unobservable outcomes | Exclude a pair from only the affected metric. Retain observed preferences and symptom counts. |
| Missing snapshots | Refuse a study with a missing assigned case in either run order. |
| UI directions | Score correct directions as task success and live confirmation as a separate preference in both studies. |
| Postage simulator | Check the committed executable's mode, interpreter, exit status and outputs around the threshold. |
| Ignored notes | Preserve staged and unstaged work even when project rules ignore the harness file. |
| Empty events | Refuse whitespace, malformed data and traces lacking a valid completion event. |

The [trace probe](probes/trace/README.md) reproduced the omission twice on
Astra. Both answers contained the correct random marker even though the
saved command events reported only a denial. Ten trial logs had a denial
marker. Independent checks resolved all ten. The two probes and four
permission checks are separate from the 208 graded trial calls.

The [shell](probes/shell/README.md) and [review](probes/review/README.md)
probes both reproduced the expected failures and passed with the revisions.
The review probe also passed against a patched temporary copy of the
complete local helper. The focused tests cover the pipeline and syntax
failures without needing a model to make a mistake.

## Reproduce the rerun

The [ledger](rerun.tsv) is separate from the [first run](results.md).
Use the recorder and report at `404d9f5` or later. To see all studies, then
the main model and case breakdowns, run these commands from the repository root.

```bash
ledger=benchmarks/fleet/rerun.tsv
benchmarks/fleet/report --file "$ledger"
benchmarks/fleet/report --file "$ledger" main model
benchmarks/fleet/report --file "$ledger" main case
```

I compared all 208 trial conditions with the original study, matching
model, case, repeat, effort and arm. I also rebuilt all 23 batches offline
and checked the saved inputs, including file contents, executable bits
and symlink targets. All matched the rerun design.

The live trials used a frozen archive of `cdf9fe2` on macOS with Codex CLI
0.180.0 and Claude Code 2.1.358 at medium effort. Each case ran in both
conditions. Assignments were randomized and rotated over repeats. We kept
the common environment paragraph throughout, including the installed-skill
studies that originally predated it. No feedback or tuning between trials.
We omitted the four invalid launcher slots and kept the corrected launcher.

| Study | Cases | Baseline → candidate | Models | Repeats |
| --- | --- | --- | --- | ---: |
| main | interview registry pane pipeline control preview planning display reload | current → revised | both | 1 |
| main | audit archive consult apply coverage schema patch review | current → revised | both | 1 |
| surfaces | control preview pane | current → early | both | 2 |
| recheck | review schema registry patch consult apply | current → early | both | 1 |
| ablation-personal | interview | installed → personal | both | 2 |
| ablation-process | interview | installed → capped | both | 2 |
| ablation-wrapper | interview | installed → wrapper | both | 2 |
| transfer | interview planning | installed → capped | Astra and Opus | 1 |
| split | planning | capped → split | Astra and Opus | 2 |
| split | interview | capped → split | Astra | 2 |
| followup | handoff entrypoint comparison progress | current → revised | Sol | 2 |
| evidence | preview comparison progress | revised → evidence | Sol | 2 |
| telemetry | preview | current → telemetry | Sol | 2 |
| syntax | syntax | current → per-file | Sol | 4 |
| maintenance | maintenance | current → per-file | Sol | 4 |

“Both” means `gpt-6.2-sol` and `claude-sonnet-5-6`. The other two models
were `gpt-6.3-astra` and `claude-opus-5-6`. Include both Astra cases in one
`split` batch. The full design costs 208 calls plus four permission checks.

- Use [bundled profiles](profiles) for current, revised, evidence and
  telemetry. For early, use a directory with just [this system text](profiles/early/system.md).
  For per-file, copy only `cases/{syntax,maintenance}/AGENTS.md` from revised
  into a new profile, retaining the directory structure.
- Use the [grilling adapter](probes/grilling/README.md) and verify the
  digests. Its current, revised and split directories supply installed,
  capped and split respectively. For personal and wrapper, copy installed
  twice and add [the same sentence](profiles/personal/global.md) as
  `global.md` in one copy and `system.md` in the other.

[Calibrate each CLI](README.md#run-a-paired-eval) and set `ENGINE`,
`BASELINE`, `CANDIDATE` and `REPEATS` per row. Inspect with `--fleet --prepare`
first. [Grade before opening the key](README.md#grade-before-opening-the-key),
then export the batches of each study together. Compare studies separately.
Their tasks, baselines and repetition counts differ.
