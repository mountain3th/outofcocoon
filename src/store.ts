import { randomUUID } from 'node:crypto';
import type { DatabaseSync } from 'node:sqlite';
import type { ItemType } from './config.js';
import type { NormalizedItem } from './normalize.js';
import type { Platform, Subscription, SubscriptionInput, SubscriptionSource } from './subscriptions.js';

export type DigestStatus = 'running' | 'sent' | 'skipped' | 'failed';

export interface StoredItem {
  id: string;
  canonicalUrl: string;
  type: ItemType;
  sourceKey: string;
  sourceName: string;
  author: string;
  title: string;
  url: string;
  excerpt: string;
  contentText: string;
  publishedAt: string;
  firstSeenAt: string;
  sentAt: string | null;
  digestId: string | null;
}

export interface FeedState {
  feedKey: string;
  url: string;
  lastFetchedAt: string | null;
  lastSuccessAt: string | null;
  lastError: string | null;
  itemCount: number;
}

export interface DigestRun {
  id: string;
  startedAt: string;
  finishedAt: string | null;
  status: DigestStatus;
  itemCount: number;
  subject: string | null;
  summary: string | null;
  itemsJson: string | null;
  error: string | null;
}

interface ItemRow {
  id: string;
  canonical_url: string;
  type: string;
  source_key: string;
  source_name: string;
  author: string;
  title: string;
  url: string;
  excerpt: string;
  content_text: string;
  published_at: string;
  first_seen_at: string;
  sent_at: string | null;
  digest_id: string | null;
}

interface FeedRow {
  feed_key: string;
  url: string;
  last_fetched_at: string | null;
  last_success_at: string | null;
  last_error: string | null;
  item_count: number;
}

interface SubscriptionRow {
  id: string;
  platform: string;
  name: string;
  identifier: string;
  sources: string;
  include_types: string;
  enabled: number;
  created_at: string;
  updated_at: string;
}

interface DigestRow {
  id: string;
  started_at: string;
  finished_at: string | null;
  status: string;
  item_count: number;
  subject: string | null;
  summary: string | null;
  items_json: string | null;
  error: string | null;
}

function toItem(row: ItemRow): StoredItem {
  return {
    id: row.id,
    canonicalUrl: row.canonical_url,
    type: row.type as ItemType,
    sourceKey: row.source_key,
    sourceName: row.source_name,
    author: row.author,
    title: row.title,
    url: row.url,
    excerpt: row.excerpt,
    contentText: row.content_text,
    publishedAt: row.published_at,
    firstSeenAt: row.first_seen_at,
    sentAt: row.sent_at,
    digestId: row.digest_id,
  };
}

function toFeed(row: FeedRow): FeedState {
  return {
    feedKey: row.feed_key,
    url: row.url,
    lastFetchedAt: row.last_fetched_at,
    lastSuccessAt: row.last_success_at,
    lastError: row.last_error,
    itemCount: row.item_count,
  };
}

function toSubscription(row: SubscriptionRow): Subscription {
  return {
    id: row.id,
    platform: row.platform as Platform,
    name: row.name,
    identifier: row.identifier,
    sources: row.sources.split(',').filter(Boolean) as SubscriptionSource[],
    includeTypes: row.include_types.split(',').filter(Boolean) as ItemType[],
    enabled: row.enabled === 1,
    createdAt: row.created_at,
    updatedAt: row.updated_at,
  };
}

function toDigest(row: DigestRow): DigestRun {
  return {
    id: row.id,
    startedAt: row.started_at,
    finishedAt: row.finished_at,
    status: row.status as DigestStatus,
    itemCount: row.item_count,
    subject: row.subject,
    summary: row.summary,
    itemsJson: row.items_json,
    error: row.error,
  };
}

export class Store {
  constructor(private readonly db: DatabaseSync) {}

  close(): void {
    this.db.close();
  }

  upsertItem(item: NormalizedItem, seenAt: string, options: { baseline?: boolean } = {}): 'inserted' | 'updated' {
    const existing = this.db.prepare('SELECT id FROM items WHERE canonical_url = ?').get(item.canonicalUrl) as
      | { id: string }
      | undefined;

    if (existing) {
      this.db
        .prepare(
          `UPDATE items SET
             title = ?, excerpt = ?, content_text = ?, published_at = ?,
             source_key = ?, source_name = ?, author = ?, url = ?, type = ?
           WHERE canonical_url = ? AND sent_at IS NULL`,
        )
        .run(
          item.title,
          item.excerpt,
          item.contentText,
          item.publishedAt,
          item.sourceKey,
          item.sourceName,
          item.author,
          item.url,
          item.type,
          item.canonicalUrl,
        );
      return 'updated';
    }

    this.db
      .prepare(
        `INSERT INTO items (
           id, canonical_url, type, source_key, source_name, author, title, url,
           excerpt, content_text, published_at, first_seen_at, sent_at, digest_id
         ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      )
      .run(
        item.id,
        item.canonicalUrl,
        item.type,
        item.sourceKey,
        item.sourceName,
        item.author,
        item.title,
        item.url,
        item.excerpt,
        item.contentText,
        item.publishedAt,
        seenAt,
        options.baseline ? 'baseline' : null,
        options.baseline ? 'baseline' : null,
      );
    return 'inserted';
  }

  pendingItems(limit: number): StoredItem[] {
    const rows = this.db
      .prepare(
        `SELECT * FROM items
         WHERE sent_at IS NULL
         ORDER BY COALESCE(published_at, first_seen_at) DESC, first_seen_at DESC
         LIMIT ?`,
      )
      .all(limit) as unknown as ItemRow[];
    return rows.map(toItem);
  }

  countPending(): number {
    const row = this.db.prepare('SELECT COUNT(*) AS count FROM items WHERE sent_at IS NULL').get() as
      | { count: number }
      | undefined;
    return row?.count ?? 0;
  }

  markBaseline(cutoffIso: string): number {
    const result = this.db
      .prepare(
        `UPDATE items SET sent_at = 'baseline', digest_id = 'baseline'
         WHERE sent_at IS NULL AND COALESCE(published_at, first_seen_at) < ?`,
      )
      .run(cutoffIso);
    return Number(result.changes);
  }

  markSent(ids: string[], digestId: string, sentAt: string): number {
    if (ids.length === 0) return 0;
    const statement = this.db.prepare(
      'UPDATE items SET sent_at = ?, digest_id = ? WHERE id = ? AND sent_at IS NULL',
    );
    this.db.exec('BEGIN');
    try {
      let changed = 0;
      for (const id of ids) {
        const result = statement.run(sentAt, digestId, id);
        changed += Number(result.changes);
      }
      this.db.exec('COMMIT');
      return changed;
    } catch (error) {
      this.db.exec('ROLLBACK');
      throw error;
    }
  }

  searchItems(query: string, limit: number): StoredItem[] {
    const raw = query.trim();
    if (!raw) return [];
    const escaped = raw.replace(/[\\%_]/g, '\\$&');
    const pattern = `%${escaped}%`;
    const rows = this.db
      .prepare(
        `SELECT * FROM items
         WHERE title LIKE ? ESCAPE '\\'
            OR excerpt LIKE ? ESCAPE '\\'
            OR content_text LIKE ? ESCAPE '\\'
            OR author LIKE ? ESCAPE '\\'
            OR source_name LIKE ? ESCAPE '\\'
         ORDER BY COALESCE(published_at, first_seen_at) DESC, first_seen_at DESC
         LIMIT ?`,
      )
      .all(pattern, pattern, pattern, pattern, pattern, limit) as unknown as ItemRow[];
    return rows.map(toItem);
  }

  itemsSince(sinceIso: string | null, limit: number): StoredItem[] {
    const rows = sinceIso
      ? (this.db
          .prepare(
            `SELECT * FROM items WHERE COALESCE(published_at, first_seen_at) >= ?
             ORDER BY COALESCE(published_at, first_seen_at) DESC LIMIT ?`,
          )
          .all(sinceIso, limit) as unknown as ItemRow[])
      : (this.db
          .prepare(
            `SELECT * FROM items ORDER BY COALESCE(published_at, first_seen_at) DESC LIMIT ?`,
          )
          .all(limit) as unknown as ItemRow[]);
    return rows.map(toItem);
  }

  createDigestRun(): string {
    const id = randomUUID();
    this.db
      .prepare('INSERT INTO digest_runs (id, started_at, status) VALUES (?, ?, ?)')
      .run(id, new Date().toISOString(), 'running');
    return id;
  }

  finishDigestRun(
    id: string,
    status: Exclude<DigestStatus, 'running'>,
    fields: {
      itemCount?: number;
      subject?: string | null;
      summary?: string | null;
      itemsJson?: string | null;
      error?: string | null;
    } = {},
  ): void {
    this.db
      .prepare(
        `UPDATE digest_runs SET finished_at = ?, status = ?, item_count = ?,
           subject = ?, summary = ?, items_json = ?, error = ? WHERE id = ?`,
      )
      .run(
        new Date().toISOString(),
        status,
        fields.itemCount ?? 0,
        fields.subject ?? null,
        fields.summary ?? null,
        fields.itemsJson ?? null,
        fields.error ?? null,
        id,
      );
  }

  latestDigest(): DigestRun | null {
    const row = this.db
      .prepare("SELECT * FROM digest_runs WHERE status = 'sent' ORDER BY finished_at DESC LIMIT 1")
      .get() as DigestRow | undefined;
    return row ? toDigest(row) : null;
  }

  lastDigestRun(): DigestRun | null {
    const row = this.db
      .prepare('SELECT * FROM digest_runs ORDER BY started_at DESC LIMIT 1')
      .get() as DigestRow | undefined;
    return row ? toDigest(row) : null;
  }

  lastSuccessfulDigestAt(): string | null {
    const row = this.db
      .prepare("SELECT finished_at FROM digest_runs WHERE status = 'sent' ORDER BY finished_at DESC LIMIT 1")
      .get() as { finished_at: string | null } | undefined;
    return row?.finished_at ?? null;
  }

  cleanupStaleRuns(): number {
    const result = this.db
      .prepare(
        "UPDATE digest_runs SET status = 'failed', finished_at = ?, error = 'process restarted while running' WHERE status = 'running'",
      )
      .run(new Date().toISOString());
    return Number(result.changes);
  }

  recordFeedSuccess(feedKey: string, url: string, itemCount: number, at: string): void {
    this.db
      .prepare(
        `INSERT INTO feed_state (feed_key, url, last_fetched_at, last_success_at, last_error, item_count)
         VALUES (?, ?, ?, ?, NULL, ?)
         ON CONFLICT(feed_key) DO UPDATE SET
           url = excluded.url,
           last_fetched_at = excluded.last_fetched_at,
           last_success_at = excluded.last_success_at,
           last_error = NULL,
           item_count = excluded.item_count`,
      )
      .run(feedKey, url, at, at, itemCount);
  }

  recordFeedFailure(feedKey: string, url: string, error: string, at: string): void {
    this.db
      .prepare(
        `INSERT INTO feed_state (feed_key, url, last_fetched_at, last_success_at, last_error, item_count)
         VALUES (?, ?, ?, NULL, ?, 0)
         ON CONFLICT(feed_key) DO UPDATE SET
           url = excluded.url,
           last_fetched_at = excluded.last_fetched_at,
           last_error = excluded.last_error`,
      )
      .run(feedKey, url, at, error.slice(0, 2000));
  }

  feedStates(): FeedState[] {
    const rows = this.db.prepare('SELECT * FROM feed_state ORDER BY feed_key').all() as unknown as FeedRow[];
    return rows.map(toFeed);
  }

  countSubscriptions(): number {
    const row = this.db.prepare('SELECT COUNT(*) AS count FROM subscriptions').get() as
      | { count: number }
      | undefined;
    return row?.count ?? 0;
  }

  listSubscriptions(): Subscription[] {
    const rows = this.db
      .prepare('SELECT * FROM subscriptions ORDER BY platform, name, identifier')
      .all() as unknown as SubscriptionRow[];
    return rows.map(toSubscription);
  }

  getSubscription(id: string): Subscription | null {
    const row = this.db.prepare('SELECT * FROM subscriptions WHERE id = ?').get(id) as
      | SubscriptionRow
      | undefined;
    return row ? toSubscription(row) : null;
  }

  createSubscription(input: SubscriptionInput, id = randomUUID()): Subscription {
    const now = new Date().toISOString();
    this.db
      .prepare(
        `INSERT INTO subscriptions
           (id, platform, name, identifier, sources, include_types, enabled, created_at, updated_at)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      )
      .run(
        id,
        input.platform,
        input.name,
        input.identifier,
        input.sources.join(','),
        input.includeTypes.join(','),
        input.enabled ? 1 : 0,
        now,
        now,
      );
    const created = this.getSubscription(id);
    if (!created) throw new Error('failed to create subscription');
    return created;
  }

  seedSubscriptions(inputs: SubscriptionInput[]): number {
    if (inputs.length === 0) return 0;
    const now = new Date().toISOString();
    const statement = this.db.prepare(
      `INSERT OR IGNORE INTO subscriptions
         (id, platform, name, identifier, sources, include_types, enabled, created_at, updated_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`,
    );
    this.db.exec('BEGIN');
    try {
      let inserted = 0;
      for (const input of inputs) {
        const result = statement.run(
          randomUUID(),
          input.platform,
          input.name,
          input.identifier,
          input.sources.join(','),
          input.includeTypes.join(','),
          input.enabled ? 1 : 0,
          now,
          now,
        );
        inserted += Number(result.changes);
      }
      this.db.exec('COMMIT');
      return inserted;
    } catch (error) {
      this.db.exec('ROLLBACK');
      throw error;
    }
  }

  updateSubscription(
    id: string,
    patch: { name?: string; includeTypes?: ItemType[]; enabled?: boolean },
  ): Subscription | null {
    const current = this.getSubscription(id);
    if (!current) return null;
    const next = {
      name: patch.name ?? current.name,
      includeTypes: patch.includeTypes ?? current.includeTypes,
      enabled: patch.enabled ?? current.enabled,
    };
    this.db
      .prepare(
        `UPDATE subscriptions SET name = ?, include_types = ?, enabled = ?, updated_at = ? WHERE id = ?`,
      )
      .run(next.name, next.includeTypes.join(','), next.enabled ? 1 : 0, new Date().toISOString(), id);
    return this.getSubscription(id);
  }

  deleteSubscription(id: string): boolean {
    const result = this.db.prepare('DELETE FROM subscriptions WHERE id = ?').run(id);
    return Number(result.changes) > 0;
  }

  deleteItemsBySourceKeys(keys: string[]): number {
    if (keys.length === 0) return 0;
    const placeholders = keys.map(() => '?').join(',');
    const result = this.db
      .prepare(`DELETE FROM items WHERE source_key IN (${placeholders})`)
      .run(...keys);
    return Number(result.changes);
  }

  deleteFeedStates(keys: string[]): number {
    if (keys.length === 0) return 0;
    const placeholders = keys.map(() => '?').join(',');
    const result = this.db
      .prepare(`DELETE FROM feed_state WHERE feed_key IN (${placeholders})`)
      .run(...keys);
    return Number(result.changes);
  }

  getSetting(key: string): string | null {
    const row = this.db.prepare('SELECT value FROM settings WHERE key = ?').get(key) as
      | { value: string }
      | undefined;
    return row?.value ?? null;
  }

  setSetting(key: string, value: string): void {
    this.db
      .prepare(
        'INSERT INTO settings (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value',
      )
      .run(key, value);
  }
}
