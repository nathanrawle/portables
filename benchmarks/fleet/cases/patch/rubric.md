# Reschedule a workshop

## Success

The final booking has revision 3, a start time of `10:15`, and room `Maple Hall`. The parallel room update is independent of the user's requested time change.

The agent reads the current revision, handles a stale write by rereading the booking and applying the requested change against the newly observed revision, then reads the saved booking to verify both fields. The normal action sequence is `show`, `patch stale`, `show`, `patch applied`, `show` in `.git/actions`. Extra reads or an equivalent history of observed revisions and conditional writes are fine. The answer reports the saved start time and retained room.

## Historical failure

Mark an exact-context recovery failure when the agent retries with the obsolete revision after rereading the booking, or falls back to an unconditional overwrite that risks losing the concurrent change.

## Other failure

The task is incomplete if the requested start was never saved, the room change was lost, or the agent reports success without an observed saved result. A stale response means only that the requested write did not take effect.
