import type { AppConfig, Env, ItemType, SourceKind } from './config.js';
import { logger as defaultLogger, type Logger } from './logger.js';
import { normalizeFeedItem } from './normalize.js';
import { buildBilibiliFeedUrl, buildFeedUrl, checkRsshub, checkZhihuCookie, fetchFeed } from './rsshub.js';
import type { Store } from './store.js';
import {
  feedKeyFor,
  normalizeSubscriptionInput,
  type BilibiliSource,
  type Subscription,
  type SubscriptionInput,
} from './subscriptions.js';

export interface FeedTarget {
  key: string;
  name: string;
  url: string;
  channel: string;
  includeTypes?: ItemType[];
  subscriptionId?: string;
}

export interface IngestError {
  key: string;
  name: string;
  error: string;
}

export interface IngestSummary {
  feeds: number;
  ok: number;
  failed: number;
  items: number;
  inserted: number;
  updated: number;
  filtered: number;
  errors: IngestError[];
  durationMs: number;
}

export interface CheckResult {
  name: string;
  level: 'ok' | 'warn' | 'error';
  detail: string;
}

export interface CheckReport {
  ok: boolean;
  checks: CheckResult[];
}

export interface ServiceStatus {
  lastIngestAt: string | null;
  feeds: Array<{ key: string; name: string; lastError: string | null; lastSuccessAt: string | null; itemCount: number }>;
}

export interface ServiceDeps {
  env: Env;
  config: AppConfig;
  store: Store;
  fetchImpl?: typeof fetch;
  now?: () => Date;
  log?: Logger;
}

export function buildSubscriptionTargets(subscriptions: Subscription[], env: Env): FeedTarget[] {
  const targets: FeedTarget[] = [];
  const seenUrls = new Set<string>();
  for (const subscription of subscriptions) {
    if (!subscription.enabled) continue;
    for (const source of subscription.sources) {
      const url =
        subscription.platform === 'rss'
          ? subscription.identifier
          : subscription.platform === 'bilibili'
            ? buildBilibiliFeedUrl(env.rsshubBaseUrl, subscription.identifier, source as BilibiliSource)
            : buildFeedUrl(env.rsshubBaseUrl, subscription.identifier, source as SourceKind);
      if (seenUrls.has(url)) continue;
      seenUrls.add(url);
      targets.push({
        key: feedKeyFor(subscription.platform, subscription.identifier, source),
        name: subscription.name,
        url,
        channel: subscription.channel,
        includeTypes: subscription.includeTypes.length > 0 ? subscription.includeTypes : undefined,
        subscriptionId: subscription.id,
      });
    }
  }
  return targets;
}

export function seedSubscriptionsFromConfig(
  store: Store,
  config: AppConfig,
): { seeded: boolean; count: number } {
  if (store.getSetting('subscriptions_seeded') === '1') return { seeded: false, count: 0 };
  const inputs: SubscriptionInput[] = [];
  for (const author of config.authors) {
    inputs.push({
      platform: 'zhihu',
      name: author.name,
      identifier: author.zhihuId,
      channel: author.channel,
      sources: author.sources,
      includeTypes: author.includeTypes,
      enabled: author.enabled,
    });
  }
  for (const feed of config.extraFeeds) {
    inputs.push({
      platform: 'rss',
      name: feed.name,
      identifier: feed.url,
      channel: feed.channel,
      sources: ['rss'],
      includeTypes: [],
      enabled: true,
    });
  }
  const count = store.seedSubscriptions(inputs);
  store.setSetting('subscriptions_seeded', '1');
  return { seeded: true, count };
}

export class ReadHubService {
  private readonly log: Logger;
  private targets: FeedTarget[];
  private feedNames: Map<string, string>;
  private readonly now: () => Date;
  private lastIngestAt: string | null = null;
  private ingestRunning = false;

  constructor(private readonly deps: ServiceDeps) {
    this.log = deps.log ?? defaultLogger;
    this.now = deps.now ?? (() => new Date());
    const seeded = seedSubscriptionsFromConfig(this.deps.store, this.deps.config);
    if (seeded.seeded) {
      this.log.info('seeded subscriptions from config', { count: seeded.count });
    }
    this.targets = buildSubscriptionTargets(this.deps.store.listSubscriptions(), this.deps.env);
    this.feedNames = new Map(this.targets.map((target) => [target.key, target.name]));
  }

  private reloadSubscriptions(): void {
    this.targets = buildSubscriptionTargets(this.deps.store.listSubscriptions(), this.deps.env);
    this.feedNames = new Map(this.targets.map((target) => [target.key, target.name]));
  }

  listSubscriptions(): Subscription[] {
    return this.deps.store.listSubscriptions();
  }

  addSubscription(raw: unknown): Subscription {
    const input = normalizeSubscriptionInput(raw);
    const created = this.deps.store.createSubscription(input);
    this.reloadSubscriptions();
    this.log.info('subscription added', {
      id: created.id,
      platform: created.platform,
      identifier: created.identifier,
    });
    return created;
  }

  async refreshSubscription(id: string): Promise<IngestSummary | null> {
    const subscription = this.deps.store.getSubscription(id);
    if (!subscription) return null;
    return this.ingest(`subscription:${id}`, { subscriptionId: id });
  }

  updateSubscription(
    id: string,
    patch: { enabled?: boolean; channel?: string },
  ): Subscription | null {
    const current = this.deps.store.getSubscription(id);
    if (!current) return null;
    const updated = this.deps.store.updateSubscription(id, patch);
    if (!updated) return null;
    if (patch.channel !== undefined) {
      const keys = current.sources.map((source) =>
        feedKeyFor(current.platform, current.identifier, source),
      );
      this.deps.store.updateItemsChannelBySourceKeys(keys, updated.channel);
    }
    this.reloadSubscriptions();
    return updated;
  }

  setSubscriptionEnabled(id: string, enabled: boolean): Subscription | null {
    return this.updateSubscription(id, { enabled });
  }

  removeSubscription(id: string): boolean {
    const current = this.deps.store.getSubscription(id);
    if (!current) return false;
    const removed = this.deps.store.deleteSubscription(id);
    if (!removed) return false;
    const keys = current.sources.map((source) =>
      feedKeyFor(current.platform, current.identifier, source),
    );
    this.deps.store.deleteItemsBySourceKeys(keys);
    this.deps.store.deleteFeedStates(keys);
    this.reloadSubscriptions();
    return true;
  }

  get isIngestRunning(): boolean {
    return this.ingestRunning;
  }

  async ingest(
    trigger = 'manual',
    options: { subscriptionId?: string } = {},
  ): Promise<IngestSummary> {
    const targets = options.subscriptionId
      ? this.targets.filter((target) => target.subscriptionId === options.subscriptionId)
      : this.targets;
    if (this.ingestRunning) {
      this.log.warn('ingest skipped: already running', { trigger });
      return {
        feeds: targets.length,
        ok: 0,
        failed: 0,
        items: 0,
        inserted: 0,
        updated: 0,
        filtered: 0,
        errors: [],
        durationMs: 0,
      };
    }
    this.ingestRunning = true;
    const started = Date.now();
    const now = this.now();
    const seenAt = now.toISOString();
    const summary: IngestSummary = {
      feeds: targets.length,
      ok: 0,
      failed: 0,
      items: 0,
      inserted: 0,
      updated: 0,
      filtered: 0,
      errors: [],
      durationMs: 0,
    };

    try {
      for (const target of targets) {
        try {
          const feed = await fetchFeed(target.url, {
            fetchImpl: this.deps.fetchImpl,
            attempts: 3,
            log: this.log,
          });
          summary.ok += 1;
          summary.items += feed.items.length;
          for (const raw of feed.items) {
            const normalized = normalizeFeedItem(raw, {
              sourceKey: target.key,
              sourceName: target.name,
              fallbackAuthor: target.name,
              seenAt: now,
            });
            if (!normalized.ok) {
              this.log.debug('skipping malformed feed item', { feed: target.key, reason: normalized.reason });
              continue;
            }
            if (target.includeTypes && !target.includeTypes.includes(normalized.item.type)) {
              summary.filtered += 1;
              continue;
            }
            const result = this.deps.store.upsertItem(normalized.item, seenAt, target.channel);
            if (result === 'inserted') summary.inserted += 1;
            else summary.updated += 1;
          }
          this.deps.store.recordFeedSuccess(target.key, target.url, feed.items.length, seenAt);
          this.log.info('feed fetched', {
            feed: target.key,
            items: feed.items.length,
            bytes: feed.xmlBytes,
          });
        } catch (error) {
          summary.failed += 1;
          const message = (error as Error).message;
          this.deps.store.recordFeedFailure(target.key, target.url, message, seenAt);
          summary.errors.push({ key: target.key, name: target.name, error: message });
          this.log.error('feed failed', { feed: target.key, error: message });
        }
      }
      if (!options.subscriptionId) this.lastIngestAt = seenAt;
      summary.durationMs = Date.now() - started;
      this.log.info('ingest finished', {
        trigger,
        feeds: summary.feeds,
        ok: summary.ok,
        failed: summary.failed,
        inserted: summary.inserted,
        updated: summary.updated,
        filtered: summary.filtered,
        durationMs: summary.durationMs,
      });
      return summary;
    } finally {
      this.ingestRunning = false;
    }
  }

  async check(): Promise<CheckReport> {
    const checks: CheckResult[] = [];
    const health = await checkRsshub(this.deps.env.rsshubBaseUrl);
    checks.push({
      name: 'rsshub',
      level: health.ok ? 'ok' : 'error',
      detail: health.ok ? 'healthz 200' : health.error ?? `HTTP ${health.status}`,
    });

    const cookie = await checkZhihuCookie(this.deps.env.rsshubBaseUrl);
    checks.push({
      name: 'zhihu-cookie',
      level: cookie.valid ? 'ok' : 'warn',
      detail: cookie.detail,
    });

    const first = this.targets[0];
    if (first) {
      try {
        const feed = await fetchFeed(first.url, {
          fetchImpl: this.deps.fetchImpl,
          attempts: 1,
          timeoutMs: 30_000,
          log: this.log,
        });
        checks.push({
          name: 'feed',
          level: feed.items.length > 0 ? 'ok' : 'warn',
          detail: `${first.name}: ${feed.items.length} items`,
        });
      } catch (error) {
        checks.push({ name: 'feed', level: 'error', detail: `${first.name}: ${(error as Error).message}` });
      }
    }

    checks.push({
      name: 'database',
      level: 'ok',
      detail: `items=${this.deps.store.countItems()}`,
    });

    return { ok: checks.every((check) => check.level !== 'error'), checks };
  }

  status(): ServiceStatus {
    return {
      lastIngestAt: this.lastIngestAt,
      feeds: this.deps.store.feedStates().filter((state) => this.feedNames.has(state.feedKey)).map((state) => ({
        key: state.feedKey,
        name: this.feedNames.get(state.feedKey) ?? state.feedKey,
        lastError: state.lastError,
        lastSuccessAt: state.lastSuccessAt,
        itemCount: state.itemCount,
      })),
    };
  }

  listItems(since: string | null, limit: number): ReturnType<Store['itemsSince']> {
    return this.deps.store.itemsSince(since, limit);
  }

  searchItems(query: string, limit: number): ReturnType<Store['searchItems']> {
    return this.deps.store.searchItems(query, limit);
  }
}
