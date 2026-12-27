# Document delegation pilot · 27 December 2026

**Neither product launched a subagent in any of the 48 Medium runs.** That includes all 12 runs with the [proposed wording](documents-proposed.md), four of them on reviews of 300 or 1,000 files. The proposed and solo profiles each produced 12 exact answers out of 12. Keep the current wording for now. The pilot gave us no evidence about worker model selection or savings from delegation.

## What the agents did

Codex used local scripts for all eight 300- and 1,000-file reviews. Claude Code used bulk searches, including grouping bookings by hall and day. On the 1,000-file task it made 34 to 117 Grep calls per run. Adding files increased the amount of work while preserving a pattern each coordinator could exploit alone.

The agents returned all 10,760 requested rows across repeated inputs, with no duplicate or extra IDs. **10,759 had both the right verdict and the right paragraph.** In the original Claude Code run on 1,000 files, the search returned both relevant revisions for file 368. The answer chose revision 28 in paragraph 7, denying the booking. Revision 65 in paragraph 5 approved it.

Three Claude Code answers added a sentence before the requested rows. These were the original and neutral 300-file answers and the original 1,000-file answer. Counting format as well as content, Codex passed 24/24 sessions and Claude Code 21/24. No fixture changed and no tool denial was recorded.

## Time and context

Elapsed seconds include startup, tool use and four seconds of quiet after Claude Code's result. Each cell is one observation. Compare profiles within a product.

| Product | Task | Neutral | Original | Proposed | Solo |
| --- | --- | ---: | ---: | ---: | ---: |
| Codex | 3 | 8 | 11 | 8 | 9 |
| Codex | 30 | 20 | 17 | 19 | 21 |
| Codex | 300 | 60 | 47 | 59 | 52 |
| Codex | 1,000 | 120 | 132 | 125 | 128 |
| Codex | Lookup | 12 | 11 | 12 | 11 |
| Codex | Linked | 11 | 13 | 14 | 9 |
| Claude Code | 3 | 7 | 7 | 7 | 7 |
| Claude Code | 30 | 14 | 16 | 14 | 15 |
| Claude Code | 300 | 81 | 98 | 82 | 80 |
| Claude Code | 1,000 | 231 | 166 | 196 | 168 |
| Claude Code | Lookup | 8 | 11 | 7 | 8 |
| Claude Code | Linked | 7 | 7 | 7 | 7 |

On 1,000 documents, Codex finished three seconds faster with the draft than with solo and used 354 fewer tokens at peak. Claude Code took 28 seconds longer and used 9,509 more tokens at peak. All four ran without children. Timing differences here cannot estimate the effect of parallel work.

| Product | Profile | Peak parent input | Total input | Output |
| --- | --- | ---: | ---: | ---: |
| Codex | Neutral | 16,417 | 58,400 | 5,470 |
| Codex | Original | 17,551 | 72,963 | 5,663 |
| Codex | Proposed | 17,169 | 71,855 | 5,623 |
| Codex | Solo | 17,523 | 72,626 | 5,677 |
| Claude Code | Neutral | 121,437 | 322,565 | 32,901 |
| Claude Code | Original | 170,756 | 290,921 | 20,614 |
| Claude Code | Proposed | 139,145 | 425,663 | 25,958 |
| Claude Code | Solo | 129,636 | 388,457 | 23,980 |

The table covers the 1,000-file reviews only. Peak is the largest observed parent request, a proxy for context pressure. Inputs include cache reads. The [sanitised results](documents.tsv) include cached tokens separately. The products account for usage differently, so token counts cannot establish a bill.

## How we ran it

- Codex CLI 0.180.0 ran `gpt-6.3-astra`. Claude Code 2.1.358 ran `claude-opus-5-6`. We set [fixed Medium effort](documents.md#live-runs-use-model-quota) for coordinators and potential children. We excluded all earlier High attempts, including one timeout and one interrupted session, and restarted at Medium.
- We ran the [six cases](documents-cases.tsv) once per product and [profile](documents.md#compare-four-profiles), serially in fresh sessions. Neutral omits the Subagents section. Original retains it, proposed replaces it and solo requires working alone. The rest of the file stayed identical. No task requested delegation.
- Codex reported `explicitRequestOnly` and had a read-only shell. Pinning effort also replaced the three built-in role descriptions and instructions in disposable homes. Claude Code exposed Task, SendMessage, Read, Glob and Grep. The [previous benchmark](delegation-results.md) demonstrated explicit delegation at High. This pilot lacked a direct request to check availability under the Medium setup.
- We graded answers and inspected tool activity before revealing each batch's assignments. An independent parser checked the decisions against the source documents. We recomputed the scores and usage from saved traces. Claude's streamed output counts were partial, so per-agent output stays unknown and session totals come from final results.

## Next experiment

Use the same tools and Medium settings on independent, differently structured documents that require judgement. Keep answers short and score each decision against a source passage. Compare original, proposed and solo with a fourth profile, directed. Give directed the proposed wording and explicitly request two concurrent workers on disjoint batches.

1. Verify that both directed workers launch, overlap, finish and contribute to the answer. If this fails, investigate the harness before revising the wording.
2. Compare directed with solo to measure the benefit of splitting the work. Compare proposed with original to measure spontaneous delegation.
3. Use three fresh sets. Look for more useful splits under the draft without losing accuracy, and lower elapsed time or peak parent input on at least two sets. Check total usage and retain the lookup control to detect needless launches.
