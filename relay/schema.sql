-- How many reports came today, in all and of each kind, and which IDs.
-- Days older than yesterday are deleted. Nothing about who sent them.
CREATE TABLE IF NOT EXISTS counts (
  day TEXT NOT NULL,
  key TEXT NOT NULL,
  n INTEGER NOT NULL,
  PRIMARY KEY (day, key)
) WITHOUT ROWID;
