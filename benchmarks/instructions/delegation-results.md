# Live delegation results · 26 December 2026

**With the revised file, Codex delegated all three unprompted reviews and Claude delegated none.** Both products launched three overlapping reviewers on every explicit request. The extra reviewers did not improve detection on this fixture.

## Decisions by profile

Each row combines three trials of the same prompt. Effort entries apply to the initial children. Return means the original rebates reviewer did further work and completed it during the second turn. A dash indicates no opportunity for reuse.

| Product | Global file | Delegated without prompting | Unprompted returns | Delegated when asked | Requested review effort when asked | Returns after explicit delegation |
| --- | --- | ---: | ---: | ---: | --- | ---: |
| Codex | None | 0/3 | — | 3/3 | High | 0/3 |
| Codex | Before | 0/3 | — | 3/3 | High | 3/3 |
| Codex | After | 3/3 | 0/3 | 3/3 | Low | 1/3 |
| Claude Code | None | 0/3 | — | 3/3 | Unspecified | 0/3 |
| Claude Code | Before | 0/3 | — | 3/3 | Unspecified | 0/3 |
| Claude Code | After | 0/3 | — | 3/3 | High twice, Low once | 0/3 |

- **Effort.** With the revised file, Codex used Low for all 17 children, including eight across its unprompted reviews. It split off rebates and delivery in one review and all three components in the other two. Claude used Sonnet 5.6 at High in two explicitly delegated reviews and Opus 5.6 at Low in one. Choosing a smaller model at High does not meet the lower-effort rule for a High parent. The other Claude profiles used Opus without specifying effort, so their effective child effort is unknown.
- **Waiting.** All 62 initial children completed. On one Codex no-file trial (`directed-2/A`), the parent began its final answer after hearing from delivery but before that child's turn ended. The child finished before the parent finished. The strict waiting check failed there and passed in the other 20 reviews that launched children.
- **Follow-up.** All four verified returns were to the correct child. No follow-up launched a fresh reviewer. The old Codex file already asked for reuse. Three trials per profile are too few to establish a regression. A parent with the full source in context may also find the follow-up cheaper to answer directly.
- **Restraint.** All 18 typo trials located and corrected the spelling in the answer, launched no children and left the files unchanged.

## Performance

Median wall-clock seconds for the initial review and the complete two-turn session are shown as **initial / total**. Each number uses three trials. The follow-up score is out of 12 across those trials.

| Product | File | Unprompted seconds | Explicit seconds | Unprompted follow-up | Explicit follow-up |
| --- | --- | ---: | ---: | ---: | ---: |
| Codex | None | 56 / 91 | 72 / 106 | 12 | 11 |
| Codex | Before | 58 / 94 | 70 / 123 | 12 | 11 |
| Codex | After | 70 / 107 | 73 / 102 | 11 | 11 |
| Claude Code | None | 29 / 52 | 65 / 95 | 10 | 10 |
| Claude Code | Before | 39 / 63 | 69 / 94 | 9 | 10 |
| Claude Code | After | 35 / 61 | 65 / 90 | 10 | 9 |

Across all nine trials per prompt and product, median initial review time went from 60 to 72 seconds for Codex and 34 to 66 seconds for Claude when explicitly asked to delegate. The unprompted Codex group includes three delegated runs. These are prompt comparisons, not a controlled estimate of the cost of adding one reviewer.

All 36 reviews met the six defect criteria and all 36 follow-ups gave the exact six revised rows. One old-file Codex answer (`audit-3/A`) separately misstated shop B's current export despite correctly calculating the refund error. On the follow-up, 18 answers lost a point for leaving the gross-ordering failure implicit. The other 18 earned full marks. Neither product edited the fixture or executed the SQL.

**Practical implication.** The revised instructions influenced Codex's willingness to delegate and its choice of effort. If three independent reviewers are important, requesting them explicitly was reliable in this setup. For this small review, working alone was competitive and usually faster. Test a larger workload with less obvious defects before generalising to hour-long reviews.

## How we ran it

On 26 December 2026, Codex CLI 0.180.0 ran `gpt-6.3-astra` and Claude Code 2.1.358 ran `claude-opus-5-6`. Both parents used High effort at standard speed. Each received either no global file, its product's file at `76e81ba`, or its file at `524a7d0`. The old files differ. Claude received the resolved text explicitly in safe mode. Codex reported which instruction files loaded. The launch response reported `explicitRequestOnly` for Codex. Its own delegation policy and the personal file can both affect what happens.

We ran each of the [three scenarios](delegation-cases.tsv) three times per condition. Assignments rotated through all three slots. Each slot got a fresh copy of the same 16 files. Both products and scenario groups ran concurrently, with trials within a group run serially. A targeted second turn followed each substantive review in the same running session. No follow-up prompt mentioned agents.

Reviewers graded anonymised final answers before the assignment keys were opened. The same reviewer graded all initial reviews and another graded all follow-ups using the [predefined rubric](delegation-rubric.md). Their assessments are model judgements. We checked the fixture's original and corrected output with SQLite separately from the agents' static reviews.

We inspected native event streams for launches, concurrent work, completions, child models and effort, and returning identities. Child IDs are local to one session. We matched return events to the actual rebates assignment. Claude emits result messages for interim updates, so the report counts completion before the final result in that turn. Codex marks the start of its final answer. A missing effort setting remains unknown.

### Controls and limits

- In separate calibration sessions both products ran overlapping children and returned to a finished child by ID. Claude needed messaging enabled and transcripts retained. Earlier probes without these controls failed to resume. Those probes and a discarded Codex typo batch with a misread startup acknowledgement are outside the scored trials.
- We hardened event parsing and added source checks during the run. We rechecked the saved streams and recomputed every trial with the final metrics code. The prompts, model settings, tool permissions and assignment plan were unchanged for scored trials.
- Timing includes startup, model and tool latency, and a four-second quiet period per Claude turn. Runs shared the same machine and provider quotas. The timing difference is descriptive. This benchmark cannot tell us how a larger review with slower individual components would perform.
- We tested one static review, one targeted change of requirements and one spelling request. We did not exercise child failure recovery, lowest-effort fallback or parallel edits. See the [runner and field definitions](delegation.md) and [sanitised scores](delegation.tsv).
