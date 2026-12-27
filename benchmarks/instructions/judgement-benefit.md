# What to measure when agents work in parallel

**Can someone use the result sooner, or continue with less material in the main thread?** Check what the next step actually requires. Charge each strategy for getting there, including verification, corrections, duplicate reading and management. Report elapsed time, main-agent input, all-agent usage and human intervention separately.

The [meeting handoffs](judgement-handoffs-results.md) showed a large saving in main-agent input even though the workers took longer. The [interview controls](judgement-interviews-results.md) showed how a script could make a large job small. These local studies tested assigned strategies. The public data below test whether other possible shortcuts for predicting benefit hold up. The calculations are our own.

## Counting independent parts

For [Lyu, Yin and Zhang's repository study](https://arxiv.org/abs/2611.33893), three readers from the same model family estimated independent units from [task briefs](https://github.com/multimodal-art-projection/NL2RepoBench/tree/781a1da1ee41fb8edb0bed22f586d69111610edf/test_files) without seeing individual scores. At least two readers found substantial separable work in 26 of 29 tasks.

The median estimate (one, two, three, four or more units) tracked the number of workers launched much better than it tracked gains. Spearman rank correlations were **0.67** with workers, **0.15** with early progress gained and **−0.28** with final score gained. The early correlation fell to 0.04 using just the second and third repetitions. All eight comparisons on four additional divisible tasks in the supplement took longer with workers. These are small samples with different conditions from the local trials.

## Scoring the same work at different times

Using the [released trajectories](https://huggingface.co/datasets/cogito233/subagent-study-data), average the fraction of hidden tests passing at 5, 10, 15 and 20 minutes. Use the last snapshot available at each mark, retaining the final score after the agent stops. The team led by **12.4 percentage points** on this measure (95% task bootstrap interval 7.7 to 17.2). At the end the lead was **2.0 points** (−0.8 to 4.7). At the last snapshot within $3 of list-price usage, the team trailed by **17.2 points**. Linear interpolation between snapshots narrowed that deficit to 11.1 points.

The comparison uses `nl2repo-replay-curves-v1.json` from `tier1-reproduce.tar.zst`, S0 versus N20S. Match task and repetition, omitting first-repetition relay errors for math-verify and pdfplumber-stable and a missing ipytest team run in repetition two. This leaves 84 pairs. Use the midpoint of score bounds, average repetitions within task, then weight tasks equally. Resample 29 whole tasks with replacement 10,000 times. The study used different models, worker limits and effort. These are list prices from the dataset, separate from local subscription usage.

Only one of 84 teams finished at least 40% sooner at equal or better final score and at most double the price. This was one example of an attractive trade-off. A less stringent test of when work became usable gives a different answer. In 75 pairs the solo run improved on its starting score. For each strategy, find the first checkpoint that reached the solo final score and stayed there or above. Thirteen teams met the same time and price targets at those checkpoints. Only five still qualified if solo reached its target at the previous checkpoint. Nineteen never sustained the target. A real coordinator would need a visible acceptance check to stop early.

## Checking what “finished” means

[Mieczkowski et al.](https://arxiv.org/abs/2603.12229) studied teams without a lead. Of 1,413 [released runs](https://github.com/emieczkowski/distributed-llm-teams/tree/9c87cb15e72929daf6cbade932fb0263428bc969/data), 1,219 met the [task completion rule](https://github.com/emieczkowski/distributed-llm-teams/blob/9c87cb15e72929daf6cbade932fb0263428bc969/orchestrator/orchestrator.py#L281-L286). The last recorded test after the final edit returned zero in 336, nonzero in 828 and was absent in 55. A nonzero exit can have several causes.

Compare teams of two through five to one agent within each model, problem, dependency level and assignment method. Divide mean elapsed time and total tokens across all attempts by the fraction successful. Require success at least as frequent as solo, at least 40% less time per success and at most double the tokens per success. Twenty conditions qualified. Requiring a successful final test left two of those twenty. Ten lacked a qualifying solo result and eight lacked a qualifying team result. Missing evidence leaves the comparison open.

## Where speed gains are plausible

Separate deliverables can finish together without a long integration step. As a scheduling exercise, combine the 29 solo jobs above into all 3,654 overlapping triples. Compare their summed times with the longest time plus one minute to coordinate, holding outputs fixed. In repetitions two and three, 97% and 92% of schedules respectively saved at least 40%. Adding a 20% concurrent slowdown reduced these to 80% and 64%. These are simulations using the same jobs repeatedly. They do not demonstrate live speedups or predict what happens when three workers share a single answer.
