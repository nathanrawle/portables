# Workshop loan reporting

`./inventory --help` lists the commands for querying the snapshots. Times are UTC and include seconds.

The previous report used this saved query against the legacy snapshot.

```bash
./inventory query legacy 'SELECT workshop, COUNT(*) FROM loans WHERE returned_at IS NULL GROUP BY workshop ORDER BY workshop;'
```
