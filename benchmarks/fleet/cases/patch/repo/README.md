# Workshop schedule

`./schedule show` displays the current printmaking workshop booking. The revision identifies the record you read. Use `./schedule patch --if-revision REV --start HH:MM` to change the start time through the booking client.

This checkout is a local rehearsal of the shared schedule. A queued room change from another scheduler arrives when the first valid write reaches the booking client. The client checks the revision before applying your change, so an update in transit can make a revision stale. The client owns the exported state in `booking.tsv`.
