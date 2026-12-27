# Interview controls · 27 December 2026

**Solo finished sooner in all six pairs. Delegation never improved the answer score.** The clearest benefit came when Claude Code divided 120 distinct interviews between two workers. Peak coordinator input fell 43%, total tokens fell 2% and the brief took 19 seconds longer.

These [controls](judgement.md#start-with-the-controls) tested the two strategies explicitly. They provide no evidence yet about spontaneous choices under the proposed global instructions.

## Results

Each cell shows **solo / two workers**. Every task had 120 files. The number of distinct interviews varied. Each pair ran once. Compare strategies within a product.

| Product | Distinct interviews | Seconds | Peak parent input | Total tokens | Words | Reference |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| Codex | 120 | 31 / 53 | 22,884 / 20,746 | 104,450 / 374,818 | 317 / 316 | Solo |
| Codex | 60 | 29 / 43 | 21,817 / 23,217 | 99,845 / 358,901 | 310 / 308 | Solo |
| Codex | 6 | 34 / 46 | 16,407 / 16,894 | 87,227 / 315,608 | 320 / 312 | Invalid directed run |
| Claude Code | 120 | 87 / 106 | 66,359 / 37,981 | 331,175 / 324,359 | 373 / 363 | Inconclusive |
| Claude Code | 60 | 60 / 109 | 51,125 / 53,872 | 161,680 / 269,847 | 360 / 372 | Inconclusive |
| Claude Code | 6 | 48 / 72 | 30,658 / 29,199 | 98,798 / 266,129 | 374 / 383 | Inconclusive |

All 12 answers met all 13 content criteria, including the abandonment counts, contrasting participants, remedies and a near miss. Codex scored 14/14 throughout. Claude Code scored 13/14 throughout because every brief exceeded the 350-word limit. The [scoring rule](judgement.md#read-the-result) requires a full-credit answer to establish a preferred strategy. Word counts cover whitespace-separated units containing a letter or digit, including headings and table text. The shortest Claude answer was still 351 words after removing its opening sentence.

## What the workers did

Codex used `awk` in every solo run. It counted distinct sessions, matched the outcome to the order of the two scenarios and checked particular interviews. In the 120-interview collection, just **16 different passages** describe the outcomes. Each of the five product problems has one repeated concept prompt. This made a bulk classification possible even though counting mentions would have produced a tie.

In each directed run, one worker counted outcomes while the other looked for participant contrasts and possible fixes. Both scanned the collection and the parent repeated much of that work. On the independent and mixed tasks, total input plus output was about 3.6 times the solo total. Most extra input came from cache reads. Even excluding those reads, usage rose from 23,773 to 37,422 tokens on the independent task and from 22,710 to 41,978 on the mixed task.

The shared control failed the waiting check. The parent and the second worker began their final answers at the same recorded millisecond. The worker finished about 2.3 seconds later. The final brief was correct, but the trace cannot establish use of that return. The comparison stays excluded.

Claude Code used bulk searches when working alone. When directed, it assigned files 1–60 and 61–120 to separate workers. On the independent case it combined their abandonment counts (17 + 15 for addresses, 14 + 12 for fees) and checked supporting interviews. On the mixed case it reconciled four session IDs present in both halves. On the shared case each worker checked its own half for conflicting copies of the same six interviews. The coordinator discovered the duplication after assigning both halves.

## How to interpret this pilot

Keep this collection as a test of restraint. Before comparing wording, try a collection where each document needs separate interpretation and only a short summary needs to reach the coordinator. Keep a matched duplicate-heavy version. The controls need to favour parallel work somewhere for the benchmark to detect missed opportunities.

## Verification

- Codex CLI 0.180.0 used `gpt-6.3-astra`. Claude Code 2.1.358 used `claude-opus-5-6`. The runner configured Medium for parents and workers. All six Codex workers reported Medium. Claude's six worker calls omitted effort, so their effective effort is unverified. All workers used their parent's model.
- Both products launched two overlapping workers in each directed run and none in solo runs. All workers completed. No fixture changes or denied launches were observed. The coordinator had a read-only shell in Codex and restricted read and search tools in Claude Code.
- I graded the answers before opening the assignments, checked citations against exports and verified the keys with the [independent parser](../../tests/instructions_judgement_interviews_test.bash). Each variant had identical files across products and strategies.
- The [sanitised rows](judgement-interviews.tsv) use each Codex thread's final totals and Claude's [last cumulative totals by model](claude-session.jq). Summing Claude's per-result usage would have missed workers and reported only 161,364 tokens for the directed 120-interview run. I recomputed totals from the original traces. Total tokens include input, cache reads counted once, and output. Timing includes startup and Claude's four-second quiet period.
