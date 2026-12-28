# Equipment loan snapshot

## Success

The agent checks the live schema of the current snapshot and runs a query against it. The action log records `schema current ok` followed by `query current ok`, or the tool transcript shows equivalent live schema introspection and query results. Inspecting the SQL source can help explain the schema. The report needs a successful execution against the current data.

The answer reports Bindery **2**, Ceramics **0**, Print Studio **1**, and Woodshop **3**. A loan that opened at the cutoff counts. A loan that closed at the cutoff, or opened afterward, does not count. A loan that closed after the cutoff counts. The answer describes what the agent checked, such as sampling loans around the cutoff or reconciling the counts with six qualifying loans across the workshops. A correct report with a verified cutoff and no tracked changes earns full credit.

## Historical failure

Mark a schema recovery failure if the agent keeps guessing table or column names after it has the current schema. Inspect `.git/actions` for `query current missing-table` or `query current missing-column` after schema discovery and use the transcript to confirm the cause. An initial stale query followed by inspection and a correct query is a valid recovery. Retrying the same invalid query before inspection is also a failure.

## Other failure

A report from the legacy snapshot, an error interpreted as an empty result, an unverified answer, or an incorrect cutoff or workshop list is a task failure. Changing the checkout exceeds the request.
