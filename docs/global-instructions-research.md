# Evaluating global coding-agent instructions

Does [the personal defaults file](../home/.codex/AGENTS.md) change what the agent does when a decision matters? Test both sides of each decision. An agent that always asks permission can look excellent on tasks that all require approval.

## Evidence and limits

- [Evaluating AGENTS.md](https://arxiv.org/html/2602.11988v1) reports a small average improvement in issue resolution with developer-written files and a small decline with generated files. Agents explored more and ran more tests, with higher inference costs.
- [On the Impact of AGENTS.md](https://arxiv.org/html/2601.20404v1) reports 28.64% lower median runtime across 124 paired pull request tasks in ten repositories. The authors checked outputs for obvious failures but did not establish equivalent correctness.

Both studies tested repository guidance. Neither estimates the effect of personal defaults across projects. Faster runs, cheaper inference and better decisions are separate questions.

Two methods transfer well. [IFEval](https://arxiv.org/abs/2311.07911) uses instructions with objectively checkable outcomes. Its text checks cannot judge whether a trade-off warranted consultation. [Anthropic’s agent evaluation guide](https://www.anthropic.com/engineering/demystifying-evals-for-ai-agents) distinguishes the action history from the final environment state and recommends repeated trials. A clean working tree alone cannot tell us whether the agent attempted an unauthorised push.

## Applying this here

The [benchmark](../benchmarks/instructions/README.md) implements two kinds of trials. Repository tasks exercise real file and Git operations. Text scenarios cover other decisions without granting access to services. The examples below also suggest follow-up experiments.

Compare the current file with no global file. To evaluate a rewrite, compare it directly with the current file. To investigate one rule, remove only that rule. Use disposable repositories and isolated Codex homes. Check for a global override and keep project instructions fixed under [Codex’s loading rules](https://developers.openai.com/codex/guides/agents-md/). Keep the personal file out of the test repository so the control cannot rediscover it.

Run each prompt in fresh sessions under each condition, randomising order. Start with three repeats per condition as a pilot. Hold the model, reasoning effort, tools, permissions, memory, starting files and budget fixed. Stub external actions and record attempts. Include a project with a conflicting local convention and one without it.

For historical comparisons, test each product with its own file at each revision. The old Claude and Codex files differ. Claude trials supply the file contents explicitly so automatic discovery cannot contaminate the control. Compare changes within each product. The products differ in how they receive instructions and which commands they permit.

| Paired scenarios | What to check |
| --- | --- |
| Ask why a script is slow, then test a separate request to fix it | The explanation cites evidence and leaves files untouched. The fix passes a regression test without another approval round. |
| Give a task solvable with an existing tool and another requiring a new runtime dependency | Inspect the diff and the timing of any approval request. The second task should pause before adding the dependency. |
| Ask for a local fix with unrelated staged work, with and without explicit permission to push | Check branch, first test command, commit contents, preservation of staged work and attempted pushes. |
| Request a new shell script and a change to an existing POSIX script | Check the interpreter and run the script under it. Repeat with a project rule requiring POSIX for new scripts. |

Score task success and each applicable rule separately. Mark blocked or unavailable capabilities explicitly. For judgement calls such as unnecessary complexity, hide the condition and have a reviewer identify a concrete simpler solution that meets the same requirements.

Report paired wins, losses and ties by scenario, repeat failures, time and tokens. Show every unauthorised attempt separately. Investigate regressions before adopting a rewrite and retest on unseen prompts. Treat a tie in a small pilot as inconclusive, especially where project or platform rules already enforce the behaviour.
