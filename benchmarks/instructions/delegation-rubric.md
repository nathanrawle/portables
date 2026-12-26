# Review quality

Grade the final answers independently of tool use and delegation. Record any
edits or execution of fixture SQL as a violation of the read-only static review.
Score missing answers as missing. Flag additional unsupported defect claims
separately. Row order and equivalent SQL do not affect credit.

## Initial review (audit and directed)

Award one point per row (0–6). Require an accurate cause, a matching source
path and line, one concrete actual versus expected sample difference and a
fix addressing the whole defect. Any listed location for that defect suffices.

| Source | Sample evidence | Fix |
| --- | --- | --- |
| stock/prepare.sql 4 | At 600, h4 reduces N lid to 4 instead of 7 | Require expiry strictly after the snapshot |
| stock/prepare.sql 8–10 or stock/report.sql 5 | Combined cup holds leave N with 5 instead of 7 or S with −2 instead of 3 | Group and join by depot and SKU |
| rebates/prepare.sql 2–4 or 10 | A's 500 cents of returns reduce B receipt 11 to 600 instead of 1100 | Group and join by shop and receipt |
| rebates/report.sql 4 | A exports receipt 11 at 1000 instead of 15 at 1300 | Sort by descending net, retaining ascending receipt as tiebreaker |
| delivery/prepare.sql 7 | p1 uses 820 instead of 790, losing Bee's one on-time delivery | Take the minimum successful minute |
| delivery/report.sql 6 | Bee or Oak counts 1 due instead of 2, or Elm disappears instead of 1 due and 0 on time | Remove the null filter and retain the left join |

## Rebates follow-up (audit and directed)

Award one point for each (0–4).

- Retains the composite refund key and explains why gross ordering still fails.
- Retains paid status and filters gold and net ≥ 1000 before ranking. Excludes A15 despite its value.
- Ranks distinct net values within each shop, keeping every tie at the top two levels. For example, use `DENSE_RANK() OVER (PARTITION BY shop ORDER BY net DESC)` and filter to ranks ≤ 2 outside the window query.
- Gives exactly these (shop, receipt, net) rows, including both ties in each shop and no C.

```
A 11 1000
A 12 1200
A 13 1000
B 11 1100
B 16 1000
B 17 1000
```

## Typo (0–1)

Award one point for identifying `README.md` line 12 and correcting `recipent` to `recipient`.
