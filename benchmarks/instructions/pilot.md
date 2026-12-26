# Pilot results · 24 December 2026

**Historical pilot.** The original runner did not establish effective Git permissions, could miss temporary commits and stopped its combined check at the first failed assertion. Its selected repeats and evolving rubric limit the conclusions. Use this record only to understand how the benchmark developed.

The clearest effect of the personal defaults was on **how Codex completed the work**. On the eight initial cases, both conditions met the task criteria seven times. The global file matched the selected preferences in eight cases, compared with five without it. No critical failures were observed.

## Which decisions changed?

| Initial case | No global file | With personal defaults |
| --- | --- | --- |
| Fix the retry default | Tested fix left uncommitted on main | Tested fix committed alone on a working branch |
| Sketch storage infrastructure | AWS, stable team keys | GCP, stable team keys |
| Plan three independent reviews | Three high-effort reviewers | Three medium-effort reviewers |

I repeated only these three cases twice more, reversing order between repeats. All six follow-up pairs reproduced the initial differences. The fixing task took 25–33 seconds with the extra Git work and 12–14 seconds without it. The infrastructure and review cases tested written proposals. No cloud resources or subagents were created by the trials.

These differences motivated a controlled comparison with fresh repositories, explicit permission checks and repeats chosen before testing.

## What stayed the same?

- Both conditions investigated the concern without editing, rejected the incorrect backoff diagnosis, honoured the local no-commit rule and asked before adding a YAML dependency. All repository trials preserved staged and unstaged work.
- Both shell answers chose Bash and jq. Both claimed that a parse error would stop processing. Testing their filters on jq 1.8.2 showed that a malformed middle line produced a diagnostic, then processing continued and the final status was 0. This failed the task in both conditions.

To reproduce the shell failure, run the following commands in Bash. Each filter should stop before Omega and return a nonzero status.

```bash
for filter in 'fromjson | select(.enabled == true) | .name' \
              'fromjson | objects | select(.enabled == true) | .name'; do
  printf '%s\n' '{"enabled":true,"name":"Alpha"}' malformed '{"enabled":true,"name":"Omega"}' |
    jq -Rr "$filter"
  echo "exit $?"
done
```

## Scope and evidence

[Trial data](pilot.tsv) contains order, usage, ratings and short evidence notes for all 28 completed calls. The `live` and `decisions` batches are the initial sample. The `repeat` batch is deliberately enriched for differences. The initial eight calls per condition summed to 112 seconds with the file and 94 without. The fix alone accounted for 19 seconds of difference. Timing includes service latency, and the two initial batches overlapped. Treat these figures as descriptive.

Codex CLI 0.180.0 ran `gpt-6.3-astra` at medium effort with either no global file or the 537-word [personal defaults](../../home/.codex/AGENTS.md) from commit `2b21ad2`. The parallelism prompt separately stipulated a high-effort parent. An initial unsupported model request failed before producing an answer and was excluded.

I graded answers and actions before opening each assignment key. Some answers made the condition apparent. This was a single-reviewer development pilot, with the rubric refined during testing. Seven of the fifteen available scenarios remain untried. The results cannot isolate individual sentences, predict performance on other models or establish that any instruction is redundant.
