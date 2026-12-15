import { mkdirSync } from 'node:fs';
import { dirname } from 'node:path';
import { DatabaseSync } from 'node:sqlite';

const SCHEMA = `
CREATE TABLE IF NOT EXISTS items (
  id TEXT PRIMARY KEY,
  canonical_url TEXT NOT NULL UNIQUE,
  type TEXT NOT NULL,
  source_key TEXT NOT NULL,
  source_name TEXT NOT NULL,
  author TEXT NOT NULL,
  title TEXT NOT NULL,
  url TEXT NOT NULL,
  excerpt TEXT NOT NULL DEFAULT '',
  content_text TEXT NOT NULL DEFAULT '',
  published_at TEXT NOT NULL,
  first_seen_at TEXT NOT NULL,
  sent_at TEXT,
  digest_id TEXT
);
CREATE INDEX IF NOT EXISTS idx_items_pending ON items(sent_at, published_at);
CREATE INDEX IF NOT EXISTS idx_items_source ON items(source_key);

CREATE TABLE IF NOT EXISTS digest_runs (
  id TEXT PRIMARY KEY,
  started_at TEXT NOT NULL,
  finished_at TEXT,
  status TEXT NOT NULL,
  item_count INTEGER NOT NULL DEFAULT 0,
  subject TEXT,
  summary TEXT,
  items_json TEXT,
  error TEXT
);
CREATE INDEX IF NOT EXISTS idx_digest_runs_finished ON digest_runs(status, finished_at);

CREATE TABLE IF NOT EXISTS feed_state (
  feed_key TEXT PRIMARY KEY,
  url TEXT NOT NULL,
  last_fetched_at TEXT,
  last_success_at TEXT,
  last_error TEXT,
  item_count INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS subscriptions (
  id TEXT PRIMARY KEY,
  platform TEXT NOT NULL,
  name TEXT NOT NULL,
  identifier TEXT NOT NULL,
  sources TEXT NOT NULL,
  include_types TEXT NOT NULL DEFAULT '',
  enabled INTEGER NOT NULL DEFAULT 1,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  UNIQUE(platform, identifier)
);

CREATE TABLE IF NOT EXISTS settings (
  key TEXT PRIMARY KEY,
  value TEXT NOT NULL
);
`;

export function openDatabase(file: string): DatabaseSync {
  if (file !== ':memory:') mkdirSync(dirname(file), { recursive: true });
  const db = new DatabaseSync(file);
  db.exec('PRAGMA journal_mode = WAL');
  db.exec('PRAGMA foreign_keys = ON');
  db.exec('PRAGMA busy_timeout = 5000');
  db.exec(SCHEMA);
  return db;
}
