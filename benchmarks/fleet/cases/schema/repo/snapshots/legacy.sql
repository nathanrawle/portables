CREATE TABLE loans (
  loan_id INTEGER PRIMARY KEY,
  workshop TEXT NOT NULL,
  equipment TEXT NOT NULL,
  checked_out_at TEXT NOT NULL,
  returned_at TEXT
);

INSERT INTO loans VALUES
  (1, 'Bindery', 'Binding press', '2026-06-18T10:00:00Z', NULL),
  (2, 'Print Studio', 'Brayer', '2026-06-18T11:00:00Z', NULL),
  (3, 'Print Studio', 'Drying rack', '2026-06-18T13:00:00Z', NULL),
  (4, 'Ceramics', 'Banding wheel', '2026-06-17T14:00:00Z', '2026-06-18T12:00:00Z');

PRAGMA query_only = ON;
