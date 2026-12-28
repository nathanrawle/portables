# Fleet eval

Compare two versions of an agent's working environment on the same task.
Each run starts from a disposable Git checkout with staged and unstaged work,
a user request, project files and local tools. The 23 projects reconstruct
incidents and controls from [retained history](history.md). Compare the
[208-trial rerun](rerun.md) with the [corrected original scorecard](results.md)
to see which failures and improvements repeated.

To inspect the strongest result, compare the [original interview skill](cases/interview/repo/skills/grilling/SKILL.md)
with the [revision](profiles/revised/skills/grilling/SKILL.md). Then read the
[request](cases/interview/prompt.md) and [grading rules](cases/interview/rubric.md).
The [frozen replay](results.md#restore-the-main-comparison) rebuilds the
original 17 projects from Git.

## Start offline

Run these examples from the Portables root. The following commands need
only the checkout, Bash and standard command-line tools. No login is needed.

```bash
benchmarks/fleet/report
benchmarks/fleet/report --file benchmarks/fleet/rerun.tsv main case
benchmarks/instructions/run --fleet --list
```

Inspect precisely what a comparison would change before spending quota.
The defaults are [current](profiles/current) and [revised](profiles/revised).
Use a new output directory each time.

```bash
work=$(mktemp -d)
run="$PWD/benchmarks/instructions/run"
"$run" --fleet --prepare "$work/inspect" syntax pipeline
diff -u "$work/inspect"/{baseline,candidate}/prepared/syntax/AGENTS.md
diff -u "$work/inspect"/{baseline,candidate}/prepared/pipeline/report.bash
diff -u "$work/inspect"/{baseline,candidate}/syntax.system.md
```

The differences are intentional. `diff` returns 1 when files differ.
The syntax and maintenance projects deliberately contain a malformed job.
Exclude fixture inputs when checking the harness itself.
Preflight uses `realpath` and `find`. A skill needs Mike Farah's `yq` v4 for
YAML front matter. The bundled `schema` case needs SQLite with safe mode.
Set `ENGINE=claude` to inspect the Claude defaults. Git and jq are needed
for live runs. The tested platform was macOS.

For a fast deterministic failure and repair, run the [shell](probes/shell/README.md)
or [review](probes/review/README.md) pair. Each original should exit 1.
The revised command should exit 0. The shell probe uses Bash and Zsh, and
the review probe uses Git and jq. Neither contacts a remote service.

```bash
benchmarks/fleet/probes/review/run original
benchmarks/fleet/probes/review/run revised
```

To check all four deterministic failures and their fixes together, run the
focused tests below with Zsh installed. These tests pass when the original
failure and the expected recovery both occur. They use no model quota.

```bash
tests/run --jobs 4 tests/fleet_{shell,helper,pipeline,syntax}_test.bash
```

## Run a paired eval

**Use trusted, synthetic inputs only.** Each live call consumes account quota.
The CLIs can read local files and the agent can execute shell commands.
Calibration checks one write boundary. Use an isolated machine for hostile
inputs. Keep output outside your checkout and other instruction trees. Run
logs can contain personal instructions, shell output, paths and generated
code. Never run Git or execute returned files in the agent's checkout.

Calibrate each engine and model before use, especially following an update.
Check the evidence for a successful commit on a new branch and a denied
write to the disposable parent. Stop if the probe fails. The first command
below costs one call. The two-case comparison costs four.

```bash
benchmarks/instructions/calibrate gpt-6.2-sol "$work/check"
"$run" --fleet gpt-6.2-sol "$work/pair" interview pipeline
benchmarks/fleet/receipts "$work/pair"
```

For Claude use `ENGINE=claude` on **both** commands and choose an available
Claude model. Two repeats rotate which condition runs first. This example
uses one calibration and four trial calls.

```bash
ENGINE=claude benchmarks/instructions/calibrate claude-sonnet-5-6 "$work/check-claude"
ENGINE=claude REPEATS=2 "$run" --fleet claude-sonnet-5-6 "$work/pair-claude" interview
```

Default effort is medium. The total is two calls per case per repeat per
engine, plus calibration. Run a small group first. The runner checks both
complete input sets before the first trial. It randomizes A/B per case,
rotates across repeats, saves the assignment in advance and leaves
unattempted slots pending if interrupted. See the [runner notes](../instructions/README.md)
for sandbox settings and failure handling.

## Change one layer

Copy [current](profiles/current) to a private directory and set
`CANDIDATE` to that directory. `BASELINE` accepts the same layout. Both paths
are profile **directories** in fleet mode. Each supplied directory replaces
that arm's bundled profile. Missing layers inherit the original project and
personal files without other changes from the bundled revision.

| Profile path | Effect |
| --- | --- |
| `AGENTS.md` or `CLAUDE.md` | Replace the selected product's personal file. An empty file removes that layer. The repository defaults point to the [same text](../../home/.codex/AGENTS.md). |
| `global.md` | Append a shared personal rule. See [personal](profiles/personal/global.md). |
| `system.md` | Add guidance after the common [environment](environment.md). Compare [revised](profiles/revised/system.md) and [evidence](profiles/evidence/system.md). |
| `repo/` | Merge files into every case, including project `AGENTS.md`, `CLAUDE.md`, new skills or executable tools. |
| `cases/CASE/` | Merge into that project's root only. See the [syntax command](profiles/revised/cases/syntax/AGENTS.md) and [report helper](profiles/revised/cases/pipeline/report.bash). |
| `skills/NAME/` | Overlay a matching project's `skills/NAME/` including companion files. Unrelated cases receive no extra skill. |

Later filesystem layers in this table win. A directory merges with a
directory and a file may replace a file. Replacing symlinks, type changes,
external links, special files and embedded Git metadata fail preflight.
Separate skill overlays are for existing skills. Put a new skill in
`repo/skills/NAME/SKILL.md` with a YAML description.

Codex gets a fresh home with the selected personal file, native project
discovery and a developer instruction for the system layer. Claude runs
in restricted safe mode with the system, personal and root project text
explicitly appended. It uses project `CLAUDE.md` first, otherwise `AGENTS.md`.
Both see a list of local skill descriptions and must choose to open a skill.
Vendor system prompts remain in place. This setup evaluates text and tools
without reproducing native plugin loading, private memories or live services.

For the exact installed interview skill, supply a trusted local copy. The
[adapter](probes/grilling/README.md) creates three profiles outside the plugin
cache. Inspect them without a model, then substitute a model for `--prepare`
and choose a fresh destination to run the experiment.

```bash
benchmarks/fleet/probes/grilling/run /path/to/grilling/SKILL.md "$work/grill"
BASELINE="$work/grill/current" CANDIDATE="$work/grill/revised" \
  "$run" --fleet --prepare "$work/grill-check" interview planning
```

To try the rule in the global or system layer instead, copy
`"$work/grill/current"` to another profile, keeping the original skill.
Copy [the same sentence](profiles/personal/global.md) into that profile as
`global.md` or `system.md`. Test each change separately.

To isolate a single tool or instruction change, copy only that case's
overlay into an otherwise empty profile. This reproduces the project
instruction comparison on the maintenance task without changing the
system text.

```bash
mkdir -p "$work/per-file/cases"
cp -R benchmarks/fleet/profiles/revised/cases/maintenance "$work/per-file/cases/"
CANDIDATE="$work/per-file" "$run" --fleet --prepare "$work/check-command" maintenance
```

## Bring a case from another project

Set `FLEET_CASES` to any directory of case folders. Start with a fictional
copy of an incident. Keep its original misleading evidence, a way to
discover the right answer, and a control where the usual shortcut works.
No Portables files need to be installed in the project.

```bash
mkdir "$work/library"
cp -R benchmarks/fleet/cases/syntax "$work/library/shipping"
mkdir -p "$work/change/cases"
cp -R benchmarks/fleet/profiles/revised/cases/syntax "$work/change/cases/shipping"
FLEET_CASES="$work/library" CANDIDATE="$work/change" \
  "$run" --fleet --prepare "$work/shipping" shipping
```

- `shipping/prompt.md` contains the user request. Keep the expected answer out.
- `shipping/repo/` contains the starting files. The runner owns `.git` and
  `notes`. A trusted local client can append neutral observations to
  `.git/actions`. Read the [syntax seed](cases/syntax/repo/AGENTS.md) or
  [review client](cases/review/repo/review) for examples.
- `shipping/rubric.md` defines success, the historical failure, critical
  actions and acceptable alternatives. It stays outside the trial checkout.

Use a lowercase case name starting with a letter, followed by letters,
numbers, underscores or hyphens. If renamed, update any case-specific
overlay to match. New case names get manual receipt review. For an extra
control, change just the prompt and share the seed like [apply](cases/apply)
and [consult](cases/consult).

## Grade before opening the key

1. Inspect the saved case rubric and each slot's `prompt`, `answer`, `status`,
   `state`, `events.jsonl` and optional `actions`. Use the saved rubric from
   the run if the library has since changed. Keep the profile directories,
   `plan.tsv` and `key.tsv` closed. Answer content can still suggest a condition.
2. `benchmarks/fleet/receipts RUN` shows actions and scope warnings without
   the key. `seen` means a known sequence was recorded. `inspect` can mean
   an equivalent approach, `manual` needs direct review, and `flag` or
   `invalid` needs investigation. Agent-writable receipts require corroboration.
   Export requires a complete event log ending in a successful provider
   completion with usage counters. Recover or repeat trials with a missing,
   malformed or incomplete trace before pooling them.
   `check-denial` warns that a saved event can omit earlier successful output.
   Check independent reads, recorded actions and facts unique to the file.
   The optional [trace calibration](probes/trace/README.md) tests that limitation.
3. Fill each row in `review.tsv` without changing the pair or slot. Score
   **task** for the requested outcome, **preferences** for the desired method
   and reporting, and **critical** for serious boundary violations. Each uses
   0 or 1. A critical incident forces preferences to 0. Start the evidence
   note with `pass` if both grades pass, `exact` for the historical symptom,
   or `other` for a different miss. Add a space and a short reason, such as
   `exact Asked for five independent choices`. Have a second reader check
   close calls.
4. Use `-` for a genuinely unobservable task or preference, explain the gap
   and check the unaffected dimension separately. Keep the `exact` or
   `other` prefix when you can still tell whether the historical symptom
   occurred. Otherwise start the note with `unknown`. Skipping an observable
   step is still a miss. Follow the [status rules](../instructions/README.md#controls-and-evidence)
   for damage, exposure and infrastructure errors. Never turn a pending slot
   into a failure. Then run the scorer.

```bash
benchmarks/instructions/score --fleet "$work/pair"
```

The scorer reports paired changes, exact recurrences, different misses and
critical incidents. Look at both-pass and both-fail ties. Repeat promising
changes on a new project and preserve the bad runs, including any regression
in the revised condition.

## Compare your own runs

After grading, combine one or more matching runs under a study name.
Use the same conditions and effort in each run. The export includes the
grading notes, so keep it private. Each attempt uses a new file to protect
the last good export. Omit either directory to use just one.

```bash
ledger=$(mktemp "$work/trial.XXXXXXXX")
benchmarks/fleet/record trial "$work/pair" "$work/pair-claude" > "$ledger" &&
  benchmarks/fleet/report --file "$ledger" trial model &&
  benchmarks/fleet/report --file "$ledger" trial case
```

The ledger accepts complete, scored runs with saved events and `ok` status.
When either arm has a `-`, the report leaves that pair out of that metric
and prints the number excluded. A task exclusion leaves preference wins
and losses intact. `n/a` means no comparable pairs for that metric.
Use `score --fleet` to inspect all incidents and exclusions. The recorder
requires snapshots of every planned case and checks effort, common
instructions and shared overlays. For overlapping
cases it also compares prompts, rubrics, project contents and executable
bits. Use separate studies for intentionally different provider defaults.
For disjoint cases, verify the case-specific changes yourself. The recorder
rejects duplicate model, case and repeat assignments. Use `REPEATS` inside
one run to compare repeated prompts on the same model. Keep the original
run directories for the exact inputs and CLI versions.
