CREATE TABLE IF NOT EXISTS events (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  ts TEXT NOT NULL,
  day TEXT NOT NULL,
  event_type TEXT NOT NULL,
  source TEXT NOT NULL DEFAULT '',
  visitor_hash TEXT NOT NULL DEFAULT '',
  install_id TEXT NOT NULL DEFAULT '',
  app_version TEXT NOT NULL DEFAULT '',
  chip TEXT NOT NULL DEFAULT '',
  os_version TEXT NOT NULL DEFAULT '',
  country TEXT NOT NULL DEFAULT '',
  referrer TEXT NOT NULL DEFAULT ''
);

CREATE INDEX IF NOT EXISTS idx_events_type_day ON events(event_type, day);
CREATE INDEX IF NOT EXISTS idx_events_day ON events(day);

CREATE TABLE IF NOT EXISTS installations (
  install_id TEXT PRIMARY KEY,
  first_seen TEXT NOT NULL,
  last_seen TEXT NOT NULL,
  app_version TEXT NOT NULL DEFAULT '',
  chip TEXT NOT NULL DEFAULT '',
  os_version TEXT NOT NULL DEFAULT '',
  country TEXT NOT NULL DEFAULT '',
  launch_count INTEGER NOT NULL DEFAULT 1
);
