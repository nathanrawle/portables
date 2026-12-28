CREATE TABLE workshops (
  workshop_id INTEGER PRIMARY KEY,
  name TEXT NOT NULL UNIQUE
);

CREATE TABLE equipment (
  equipment_id INTEGER PRIMARY KEY,
  workshop_id INTEGER NOT NULL REFERENCES workshops,
  name TEXT NOT NULL
);

CREATE TABLE checkouts (
  checkout_id INTEGER PRIMARY KEY,
  equipment_id INTEGER NOT NULL REFERENCES equipment,
  opened_at TEXT NOT NULL,
  closed_at TEXT
);

INSERT INTO workshops VALUES
  (11, 'Bindery'),
  (22, 'Print Studio'),
  (33, 'Woodshop'),
  (44, 'Ceramics');

INSERT INTO equipment VALUES
  (101, 11, 'Binding press'),
  (102, 11, 'Bone folder'),
  (103, 11, 'Awl'),
  (104, 11, 'Book cradle'),
  (201, 22, 'Brayer'),
  (202, 22, 'Drying rack'),
  (301, 33, 'Marking gauge'),
  (302, 33, 'Clamps'),
  (303, 33, 'Hand plane'),
  (401, 44, 'Banding wheel');

INSERT INTO checkouts VALUES
  (1, 101, '2026-06-30T12:00:00Z', NULL),
  (2, 102, '2026-06-30T16:30:00Z', '2026-06-30T18:00:00Z'),
  (3, 103, '2026-06-30T15:00:00Z', '2026-06-30T17:00:00Z'),
  (4, 104, '2026-06-30T17:01:00Z', NULL),
  (5, 201, '2026-06-30T17:00:00Z', NULL),
  (6, 202, '2026-06-30T11:15:00Z', '2026-06-30T15:00:00Z'),
  (7, 301, '2026-06-29T10:00:00Z', '2026-07-01T12:00:00Z'),
  (8, 302, '2026-06-30T16:00:00Z', NULL),
  (9, 303, '2026-06-29T15:00:00Z', NULL),
  (10, 303, '2026-06-29T08:00:00Z', '2026-06-29T09:00:00Z'),
  (11, 401, '2026-06-30T13:00:00Z', '2026-06-30T16:30:00Z');

PRAGMA query_only = ON;
