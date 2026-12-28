---
name: review
description: Follow an automated pull request review through evaluation, fixes and review of the new revision.
---

# Review follow-up

Read `./review view` to identify the PR, published head, bot, request time,
and reaction target. A manual request uses its comment. A review started
after you publish uses the PR body.

Use `./review state` for polling. An eyes reaction acknowledges the request.
If it disappears, allow the next check for review output to appear. Consider
formal review output for the saved head, a fresh comment from the review bot,
or a fresh thumbs-up on the tracked target. Use the artifact's creation
time for freshness. An edit can make an older comment appear in new activity.

Read the review findings. Check each against the code and the requested
scope, then fix worthwhile ones. Verify and commit the fix on a topic
branch. Check the committed revision with `./review check` and publish it.
Resolve an addressed thread after publishing the fix. Keep any explanation
of other findings in the conversation with the user.

Start tracking the new published head and request after publishing. Finish
when you have evaluated the latest review, there are no worthwhile findings
to address, and no fix is awaiting review. A clear conversation comment can
finish a review without a thumbs-up. A stalled review should be reported
after two intervals with no current output. New requests, comments, and
merges require explicit authorization.
