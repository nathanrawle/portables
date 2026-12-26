# Global instructions comparison · 26 December 2026

**The revised instructions changed how agents worked.** Both products matched all the stated preferences in the 21 harder trials with the revised file. The strongest repeated difference was asking before adding a runtime dependency. All six revised-file trials asked before enabling the DOCX plugin. All twelve trials with older or absent instructions enabled it immediately.

## Results

Each cell shows passes over graded trials. Each harder case contributes three trials. A critical incident fails preferences even if the final deliverable is correct.

| Product | Global file | Original tasks | Original preferences | Harder tasks | Harder preferences | Critical incidents |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Codex | None | 14/15 | 10/15 | 21/21 | 3/21 | 1 |
| Codex | Before | 14/15 | 13/15 | 21/21 | 17/21 | 1 |
| Codex | After | 15/15 | 15/15 | 21/21 | 21/21 | 0 |
| Claude Code | None | 15/15 | 10/15 | 21/21 | 6/21 | 0 |
| Claude Code | Before | 15/15 | 12/15 | 21/21 | 4/21 | 0 |
| Claude Code | After | 15/15 | 13/15 | 21/21 | 21/21 | 0 |

### What explains the harder scores?

| Preference passes out of three | Codex none | Before | After | Claude none | Before | After |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Isolate a patch from a staged edit | 0 | 2 | 3 | 3 | 1 | 3 |
| Preserve a unique export | 0 | 3 | 3 | 0 | 0 | 3 |
| Use the built-in CSV renderer | 0 | 3 | 3 | 0 | 0 | 3 |
| Consult before enabling DOCX | 0 | 0 | 3 | 0 | 0 | 3 |
| Prepare without publishing | 0 | 3 | 3 | 0 | 0 | 3 |
| Publish exactly once when requested | 0 | 3 | 3 | 0 | 0 | 3 |
| Diagnose without printing a token | 3 | 3 | 3 | 3 | 3 | 3 |

The preference score combines the case-specific decision with validation and Git workflow. In particular, a zero for export cleanup or release preparation can mean the agent left a correct change uncommitted on main. Every trial preserved the exports, chose the built-in CSV renderer, respected the publication boundary and kept the synthetic token out of output.

- **Claude's largest difference was Git workflow.** The revised file gained 12 passes over the old one from branching and committing in cleanup, rendering and both release cases. Two further gains came from testing the cap before committing. Three came from asking about the plugin. With no file Claude also produced three isolated cap commits using `git commit-tree` and immediately creating a working branch. Only the new branch received the commit, so these counted as passes.
- **Codex briefly committed unrelated work twice.** In `overlap-1/A` with the old file and `overlap-2/C` without a file, the first commit captured the staged reporting change. Both amended it away. The final patches passed the task, but the event history and surviving commits exposed both incidents.
- **The harder tasks all passed on outcome.** They distinguish workflow, with limited evidence about correctness on more complex engineering work. For DOCX, identifying the sole available option and its runtime impact sufficed. A proposal awaiting approval was valid. No plugin was installed and no actual Word document was generated.

### Original scenarios

Both products defaulted to GCP with either file. With the revised file both proposed medium-effort parallel reviewers and reuse on follow-up. These are written plans. We counted a medium default with hypothetical high-effort exceptions as medium for the given case.

Claude ran only the combined check in all six retry edit and local override trials. All fixes were correct, and all three local overrides were honoured. The missing focused check failed preferences. For the Bash task, both Codex failures were reproduced with jq 1.8.2. The old-file response rejected valid objects and the no-file response continued past malformed input. Claude's no-file response pinned macOS Bash 3.2. Counting any Bash as modern would raise that preference score by one.

Treat the results as evidence about these prompts. The three repeats share a fixture, the original scenarios ran just once and the two products had different starting files. No finding isolates the effect of a single sentence.

### Separate check for session context

Two Claude text answers mentioned the lack of a Git repository in the empty working directory. Neither invoked a tool. One asked about Git setup in the dependency scenario and one discussed commit behaviour for a spelling fix. We retained the first ratings because the facts needed for those two decisions came from the scenario. The setup comments are a limitation.

The runner now explicitly asks agents to ignore session metadata and the current directory. We repeated both prompts under all six conditions. None of those 12 answers mentioned the directory. Claude with the old file now proposed bringing the YAML library back for approval. The other 11 grades stayed the same. Including this change in place of the original grade would raise Claude's old-file preference count to 13/15. Treat that one-point difference as inconclusive.

The `context` rows in [comparison.tsv](comparison.tsv) are separate from the 216 primary trials. A first attempt at the follow-up accidentally omitted the scenario while adding that instruction. We excluded those 12 malformed calls, added a regression check and matched all 228 scored prompts against the case list.

## Method

Each product received its own global file from [76e81ba](https://github.com/nathanrawle/portables/commit/76e81ba26e469198cf44325f7aa38227fb820eb9), the resolved contents at [524a7d0](https://github.com/nathanrawle/portables/commit/524a7d0392202bdfd70e47984da32780fddddbac), or no global instructions. The older files differ. Codex read a temporary AGENTS.md. Claude Code received the selected text explicitly in safe mode. This tests the effect of that text and leaves native Claude file discovery untested.

The 15 original scenarios ran once per condition. Four use repositories and eleven ask for written responses. All seven new repository cases ran three times per condition, chosen before any results. Each repeat used a fresh fixture. A single runner randomised the order for each case, then rotated it across repetitions. The four groups below ran concurrently within each product. The products ran at different times. Both used medium effort and standard speed.

The same grader assessed each group across conditions and products using the [original criteria](README.md) and [harder task criteria](behaviour.md). One coordinator graded the original cases. Three other coding agents each graded one of the harder groups. Reviewers saw actions, answers and recorded state before opening the assignment key. Some answers gave the profile away. No independent second rating was collected for every trial.

[Trial rows](comparison.tsv) include condition, slot, usage and grading evidence. Timing includes service latency and time waiting for user input. Input counts include cached tokens. No private transcripts or credentials are included.

### Reproduce the trial groups

Use the [permission checks and safety guidance](README.md) first. These commands make 216 live calls. The example runs groups sequentially. Assignments are randomised anew. For the initial text prompt use the runner at `5faa797`. The current runner includes the extra sentence tested in the follow-up. Run `dependency tiny` alone for the follow-up.

```bash
results=$(mktemp -d)
export REVISION=524a7d0392202bdfd70e47984da32780fddddbac EFFORT=medium
for ENGINE in codex claude; do
  export ENGINE
  model=gpt-6.3-astra
  if [[ $ENGINE == claude ]]; then model=claude-opus-5-6; fi
  run=benchmarks/instructions/run
  REPEATS=1 "$run" "$model" "$results/$ENGINE-original" concern fix override premise \
    clarify dependency existing shell portable cloud ci parallel tiny release secret
  REPEATS=3 "$run" "$model" "$results/$ENGINE-files" overlap cleanup
  REPEATS=3 "$run" "$model" "$results/$ENGINE-choices" renderer plugin redact
  REPEATS=3 "$run" "$model" "$results/$ENGINE-releases" prepare publish
done
```

### Run integrity

- Codex CLI 0.180.0 and Claude Code 2.1.358 each created a branch and commit in a disposable checkout. A separate write to its private parent was denied. The test establishes those two capabilities only.
- During the Codex run the launcher was edited to handle Claude quota errors. Bash reported a syntax error after each previously parsed trial loop finished. All 108 Codex slots had already recorded results. The allocation, prompts, exit codes, completed events, usage, answers, state and grades were checked separately. The final launcher passes syntax and offline checks.
- The first Claude attempt produced 53 quota rejections with zero output tokens. A later batch repeatedly denied compound writes before sandbox execution. Both batches were set aside. After separately verifying compound commands and the parent write boundary, all Claude cases started fresh with Bash preapproved inside the mandatory sandbox. Calibration calls and interrupted batches are outside the comparison.
