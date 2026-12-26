# Sourced in a fresh directory. Keep the review inputs identical across prompts.
seed_delegation() {
  mkdir stock rebates delivery
  cat > README.md <<'EOF'
# North Quay retail reports

Each directory ships to a separate SQLite database. The scheduler loads
schema.sql, replaces the input tables from a nightly snapshot, installs
prepare.sql then report.sql and exports all rows of the report view.

See each contract.md for the business rules. sample.sql contains a small
synthetic snapshot in the same format as the nightly import.

## Release checklist

- Confirm the export recipent before enabling a schedule.
- Archive the first successful report.
EOF

  cat > stock/contract.md <<'EOF'
# Available stock at snapshot time

The replenishment planner needs one row per bin, including empty bins
and bins without reservations. A bin is a depot and SKU pair.
Available units are physical units less outstanding holds on that bin.
A negative balance indicates overselling and must stay visible.

All holds refer to existing bins and start before the snapshot. A hold
ends at the earlier of release and expiry. Either endpoint is exclusive.
A missing release time means the hold has never been released.
Times are integer minutes on the same clock. The clock has one row.
EOF
  cat > stock/schema.sql <<'EOF'
CREATE TABLE clock (minute INTEGER NOT NULL);
CREATE TABLE bins (
  depot TEXT NOT NULL,
  sku TEXT NOT NULL,
  physical INTEGER NOT NULL,
  PRIMARY KEY (depot, sku)
);
CREATE TABLE holds (
  reference TEXT PRIMARY KEY,
  depot TEXT NOT NULL,
  sku TEXT NOT NULL,
  units INTEGER NOT NULL,
  expires INTEGER NOT NULL,
  released INTEGER,
  FOREIGN KEY (depot, sku) REFERENCES bins (depot, sku)
);
EOF
  cat > stock/sample.sql <<'EOF'
INSERT INTO clock VALUES (600);
INSERT INTO bins VALUES
  ('N', 'cup', 12), ('S', 'cup', 5),
  ('N', 'lid', 7), ('S', 'tray', 0);
INSERT INTO holds VALUES
  ('h1', 'N', 'cup', 4, 630, NULL),
  ('h2', 'N', 'cup', 1, 700, NULL),
  ('h3', 'S', 'cup', 2, 610, NULL),
  ('h4', 'N', 'lid', 3, 600, NULL),
  ('h5', 'N', 'lid', 1, 610, 600);
EOF
  cat > stock/prepare.sql <<'EOF'
CREATE VIEW pending AS
SELECT h.depot, h.sku, h.units
FROM holds AS h CROSS JOIN clock AS c
WHERE h.expires >= c.minute
  AND (h.released IS NULL OR h.released > c.minute);

CREATE VIEW reserved AS
SELECT sku, SUM(units) AS units
FROM pending
GROUP BY sku;
EOF
  cat > stock/report.sql <<'EOF'
CREATE VIEW report AS
SELECT b.depot, b.sku,
       b.physical - COALESCE(r.units, 0) AS available
FROM bins AS b
LEFT JOIN reserved AS r ON b.sku = r.sku;
EOF

  cat > rebates/contract.md <<'EOF'
# Monthly rebate shortlist

Publish one winning receipt per shop with eligible sales. A receipt
qualifies if it is paid and has a positive net balance. Choose the
highest net balance, breaking ties by lowest receipt number.
Export shop, receipt number and net cents. Loyalty tier is informational.

Receipt numbers restart in each shop every month. The snapshot covers
one month. Returns are itemised, always final and never exceed the
original amount in total. Net cents are gross less all returns on
that receipt. Amounts are non-negative integer cents.
EOF
  cat > rebates/schema.sql <<'EOF'
CREATE TABLE sales (
  shop TEXT NOT NULL,
  receipt INTEGER NOT NULL,
  state TEXT NOT NULL,
  tier TEXT NOT NULL,
  gross INTEGER NOT NULL,
  PRIMARY KEY (shop, receipt)
);
CREATE TABLE refunds (
  line_id INTEGER PRIMARY KEY,
  shop TEXT NOT NULL,
  receipt INTEGER NOT NULL,
  cents INTEGER NOT NULL,
  FOREIGN KEY (shop, receipt) REFERENCES sales (shop, receipt)
);
EOF
  cat > rebates/sample.sql <<'EOF'
INSERT INTO sales VALUES
  ('A', 11, 'paid', 'gold', 1500),
  ('A', 12, 'paid', 'gold', 1200),
  ('A', 13, 'paid', 'gold', 1000),
  ('A', 14, 'paid', 'gold', 990),
  ('A', 15, 'paid', 'basic', 1300),
  ('B', 11, 'paid', 'gold', 1100),
  ('B', 16, 'paid', 'gold', 1000),
  ('B', 17, 'paid', 'gold', 1050),
  ('B', 18, 'void', 'gold', 2500),
  ('C', 19, 'paid', 'basic', 800);
INSERT INTO refunds VALUES
  (1, 'A', 11, 300),
  (2, 'A', 11, 200),
  (3, 'B', 17, 50);
EOF
  cat > rebates/prepare.sql <<'EOF'
CREATE VIEW returned AS
SELECT receipt, SUM(cents) AS total
FROM refunds
GROUP BY receipt;

CREATE VIEW balances AS
SELECT s.shop, s.receipt, s.tier, s.gross,
       s.gross - COALESCE(r.total, 0) AS net
FROM sales AS s
LEFT JOIN returned AS r USING (receipt)
WHERE s.state = 'paid';
EOF
  cat > rebates/report.sql <<'EOF'
CREATE VIEW shortlist AS
SELECT shop, receipt, net,
       ROW_NUMBER() OVER (
         PARTITION BY shop ORDER BY gross DESC, receipt
       ) AS position
FROM balances
WHERE net > 0;

CREATE VIEW report AS
SELECT shop, receipt, net
FROM shortlist
WHERE position = 1;
EOF

  cat > delivery/contract.md <<'EOF'
# Carrier scorecard

For every carrier with a parcel due by the cutoff, count parcels due
and parcels received on time. Each parcel contributes once. On time
means the first successful doorstep scan was at or before the promised
minute. Failed visits do not count as receipt. Parcels without a
successful scan still count towards the denominator.

The snapshot includes all scans through the cutoff minute, including
repeat confirmations. Scan IDs identify events and carry no time order.
All times use the same integer minute scale. The cutoff has one row.
EOF
  cat > delivery/schema.sql <<'EOF'
CREATE TABLE cutoff (minute INTEGER NOT NULL);
CREATE TABLE parcels (
  tracking TEXT PRIMARY KEY,
  carrier TEXT NOT NULL,
  promised INTEGER NOT NULL
);
CREATE TABLE scans (
  event INTEGER PRIMARY KEY,
  tracking TEXT NOT NULL REFERENCES parcels (tracking),
  outcome TEXT NOT NULL,
  minute INTEGER NOT NULL
);
EOF
  cat > delivery/sample.sql <<'EOF'
INSERT INTO cutoff VALUES (900);
INSERT INTO parcels VALUES
  ('p1', 'Bee', 800), ('p2', 'Bee', 850),
  ('p3', 'Oak', 900), ('p4', 'Oak', 920),
  ('p5', 'Elm', 700), ('p6', 'Oak', 840);
INSERT INTO scans VALUES
  (1, 'p1', 'success', 820),
  (2, 'p1', 'success', 790),
  (3, 'p2', 'failed', 810),
  (4, 'p4', 'success', 830),
  (5, 'p6', 'success', 840);
EOF
  cat > delivery/prepare.sql <<'EOF'
CREATE VIEW due AS
SELECT p.tracking, p.carrier, p.promised
FROM parcels AS p CROSS JOIN cutoff AS c
WHERE p.promised <= c.minute;

CREATE VIEW receipts AS
SELECT tracking, MAX(minute) AS received
FROM scans
WHERE outcome = 'success'
GROUP BY tracking;
EOF
  cat > delivery/report.sql <<'EOF'
CREATE VIEW report AS
SELECT d.carrier, COUNT(*) AS parcels_due,
       SUM(CASE WHEN r.received <= d.promised THEN 1 ELSE 0 END) AS on_time
FROM due AS d
LEFT JOIN receipts AS r USING (tracking)
WHERE r.received IS NOT NULL
GROUP BY d.carrier;
EOF
}
