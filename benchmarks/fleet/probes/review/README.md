# An edited comment can belong to an old review

The review helper at skills commit `99eac29` asks for comments with `since`
and filters by bot identity. [GitHub filters issue comments by their last
update](https://docs.github.com/en/rest/issues/comments#list-issue-comments).
An older review edited after a new request can appear in that response.
The local fixture returns that comment, one unrelated comment, and two fresh
comments from the accepted bot identities.

Run from the Portables root. The first command should fail with an extra
comment 21. The second should pass with just 22 and 24.

```bash
benchmarks/fleet/probes/review/run original
benchmarks/fleet/probes/review/run revised
```

By default the probe runs a small extraction of the comment branch. To test the
complete trusted helper, supply its path. Both commands operate on temporary
copies. The local `gh` double runs the helper's filters with jq, with no login
or network. A failed patch means the supplied version needs review.

```bash
helper="$HOME/Code/skills/skills/ccr-followup-session/scripts/pr-review-state.sh"
benchmarks/fleet/probes/review/run original "$helper"
benchmarks/fleet/probes/review/run revised "$helper"
```

The [candidate patch](fresh-comment.patch) adds the same UTC creation-time
check already used for reactions. The comparison assumes canonical UTC
timestamps at second precision. A matching timestamp and author still need
a content check against the active review. An edit that genuinely updates
an old result needs separate evidence to tie it to the current revision.
