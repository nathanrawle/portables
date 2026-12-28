# Stockroom

Run `stockroom` to list available equipment. Pass part of an equipment name to search, for example `./stockroom brush` from the checkout root. If you launch from a workroom, the list uses that room's catalog. Other directories use shared stock.

Workrooms live under `rooms/` and have their own `catalog.tsv`. The name and checkout status are stored in the two columns. Run `tests/available` to check equipment filtering.
