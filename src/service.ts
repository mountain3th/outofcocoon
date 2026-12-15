import { mkdir, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import {
  llmConfigured,
  mailConfigured,
  type AppConfig,
  type Env,
  type ItemType,
  type SourceKind,
} from './config.js';
import { formatDateLabel, formatDateTime, truncate } from './html.js';
import { summarizeItems, type LlmItem } from './llm.js';
import { logger as defaultLogger, type Logger } from './logger.js';
import type { Mailer } from './mailer.js';
import { normalizeFeedItem } from './normalize.js';
import { renderHtml, renderSubject, renderText, type DigestItemView, type DigestView } from './render.js';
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

export interface DigestOptions {
  dryRun?: boolean;
  noLlm?: boolean;
  trigger?: string;
}

export interface DigestOutcome {
  status: 'sent' | 'skipped' | 'failed' | 'dry_run' | 'running';
  runId?: string;
  itemCount: number;
  subject?: string;
  summary?: string | null;
  error?: string;
  outbox?: { html: string; text: string };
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
  lastDigestAt: string | null;
  pending: number;
  digestRunning: boolean;
  feeds: Array<{ key: string; name: string; lastError: string | null; lastSuccessAt: string | null; itemCount: number }>;
  mailConfigured: boolean;
  llmConfigured: boolean;
}

export interface ServiceDeps {
  env: Env;
  config: AppConfig;
  store: Store;
  mailer?: Mailer;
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
  private digestRunning = false;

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

  setSubscriptionEnabled(id: string, enabled: boolean): Subscription | null {
    const updated = this.deps.store.updateSubscription(id, { enabled });
    if (updated) this.reloadSubscriptions();
    return updated;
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

  get isDigestRunning(): boolean {
    return this.digestRunning;
  }

  get isIngestRunning(): boolean {
    return this.ingestRunning;
  }

  retryNeeded(): boolean {
    const last = this.deps.store.lastDigestRun();
    return last?.status === 'failed' && this.deps.store.countPending() > 0;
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
    const hasSentDigest = this.deps.store.lastSuccessfulDigestAt() !== null;
    // Feeds that have succeeded before already passed their own initial lookback window.
    // A newly added author therefore behaves like a first run instead of flooding the digest
    // with everything RSSHub currently returns.
    const knownFeeds = new Set(
      this.deps.store
        .feedStates()
        .filter((state) => state.lastSuccessAt !== null)
        .map((state) => state.feedKey),
    );
    const cutoff = new Date(now.getTime() - this.deps.config.initialLookbackHours * 3600_000);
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
            const baseline =
              (!hasSentDigest || !knownFeeds.has(target.key)) &&
              normalized.item.publishedAt < cutoff.toISOString();
            const result = this.deps.store.upsertItem(normalized.item, seenAt, { baseline });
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

  async runDigest(options: DigestOptions = {}): Promise<DigestOutcome> {
    if (this.digestRunning) {
      this.log.warn('digest skipped: already running', { trigger: options.trigger });
      return { status: 'running', itemCount: 0 };
    }
    this.digestRunning = true;
    const now = this.now();

    try {
      const items = this.deps.store.pendingItems(this.deps.config.maxItemsPerDigest);
      const totalPending = this.deps.store.countPending();

      if (options.dryRun) {
        const view = await this.buildView(items, totalPending, now, options.noLlm ?? false);
        const outbox = await this.writeOutbox(view, now);
        this.log.info('digest dry run written', { items: items.length, ...outbox });
        return {
          status: 'dry_run',
          itemCount: items.length,
          subject: renderSubject(view),
          summary: view.summary,
          outbox,
        };
      }

      const runId = this.deps.store.createDigestRun();
      try {
        if (items.length === 0 && !this.deps.config.sendWhenEmpty) {
          this.deps.store.finishDigestRun(runId, 'skipped', { itemCount: 0, error: 'no new items' });
          this.log.info('digest skipped: no new items', { runId });
          return { status: 'skipped', runId, itemCount: 0 };
        }
        if (!mailConfigured(this.deps.env) || !this.deps.mailer) {
          throw new Error('SMTP is not configured: fill SMTP_USER, SMTP_PASS and MAIL_FROM in .env');
        }

        const view = await this.buildView(items, totalPending, now, options.noLlm ?? false);
        const subject = renderSubject(view);
        const html = renderHtml(view);
        const text = renderText(view);
        const messageId = await this.deps.mailer.send({ subject, html, text });
        const sentAt = this.now().toISOString();
        const marked = this.deps.store.markSent(
          items.map((item) => item.id),
          runId,
          sentAt,
        );
        this.deps.store.finishDigestRun(runId, 'sent', {
          itemCount: items.length,
          subject,
          summary: view.summary,
          itemsJson: JSON.stringify(view.items),
        });
        this.log.info('digest sent', {
          runId,
          itemCount: items.length,
          marked,
          messageId,
          subject,
          llm: view.summary ? 'ok' : 'fallback',
          trigger: options.trigger,
        });
        return {
          status: 'sent',
          runId,
          itemCount: items.length,
          subject,
          summary: view.summary,
        };
      } catch (error) {
        const message = (error as Error).message;
        this.deps.store.finishDigestRun(runId, 'failed', { itemCount: items.length, error: message });
        this.log.error('digest failed', { runId, error: message, trigger: options.trigger });
        return { status: 'failed', runId, itemCount: items.length, error: message };
      }
    } finally {
      this.digestRunning = false;
    }
  }

  private async buildView(
    items: ReturnType<Store['pendingItems']>,
    totalPending: number,
    now: Date,
    noLlm: boolean,
  ): Promise<DigestView> {
    const llmItems: LlmItem[] = items.slice(0, this.deps.config.llmMaxItems).map((item) => ({
      id: item.id,
      author: item.author,
      type: item.type,
      title: item.title,
      publishedAt: item.publishedAt,
      text: item.contentText,
    }));

    let summary: string | null = null;
    let summaryError: string | null = null;
    if (!noLlm && llmItems.length > 0) {
      const result = await summarizeItems(llmItems, this.deps.env.llm, {
        fetchImpl: this.deps.fetchImpl,
        log: this.log,
      });
      summary = result.summary;
      summaryError = result.error;
    } else if (noLlm) {
      summaryError = 'LLM disabled by flag';
    }

    const feedErrors = this.deps.store
      .feedStates()
      .filter((state) => state.lastError)
      .map((state) => `${this.feedNames.get(state.feedKey) ?? state.feedKey}: ${truncate(state.lastError ?? '', 90)}`);

    const viewItems: DigestItemView[] = items.map((item) => ({
      id: item.id,
      title: item.title,
      url: item.url,
      type: item.type,
      author: item.author,
      publishedAt: item.publishedAt,
      excerpt: item.excerpt,
      sourceName: item.sourceName,
    }));

    return {
      dateLabel: formatDateLabel(now, this.deps.config.timezone),
      generatedAt: `${formatDateTime(now, this.deps.config.timezone)} (${this.deps.config.timezone})`,
      timezone: this.deps.config.timezone,
      items: viewItems,
      totalPending,
      summary,
      summaryError,
      feedErrors,
    };
  }

  private async writeOutbox(view: DigestView, now: Date): Promise<{ html: string; text: string }> {
    const dir = join(this.deps.env.dataDir, 'outbox');
    await mkdir(dir, { recursive: true });
    const stamp = now.toISOString().replace(/[:.]/g, '-');
    const htmlPath = join(dir, `readhub-${stamp}.html`);
    const textPath = join(dir, `readhub-${stamp}.txt`);
    await writeFile(htmlPath, renderHtml(view), 'utf8');
    await writeFile(textPath, renderText(view), 'utf8');
    return { html: htmlPath, text: textPath };
  }

  async sendTestEmail(): Promise<string> {
    if (!this.deps.mailer || !mailConfigured(this.deps.env)) {
      throw new Error('SMTP is not configured: fill SMTP_USER, SMTP_PASS and MAIL_FROM in .env');
    }
    const now = this.now();
    const view: DigestView = {
      dateLabel: formatDateLabel(now, this.deps.config.timezone),
      generatedAt: `${formatDateTime(now, this.deps.config.timezone)} (${this.deps.config.timezone})`,
      timezone: this.deps.config.timezone,
      items: [
        {
          id: 'test-1',
          title: '测试：如何验证 ReadHub 邮件排版？',
          url: 'https://www.zhihu.com/question/1/answer/1',
          type: 'answer',
          author: 'ReadHub',
          publishedAt: now.toISOString(),
          excerpt: '这是一条测试条目，用于检查类型徽章、标题、摘要与链接的排版。',
          sourceName: 'ReadHub 测试',
        },
        {
          id: 'test-2',
          title: '测试：想法类型',
          url: 'https://www.zhihu.com/pin/1',
          type: 'pin',
          author: 'ReadHub',
          publishedAt: now.toISOString(),
          excerpt: '如果你收到这封邮件，说明 163 SMTP、HTML 渲染和纯文本备份都工作正常。',
          sourceName: 'ReadHub 测试',
        },
      ],
      totalPending: 2,
      summary: '这是一封 ReadHub 测试邮件，用于确认 SMTP 配置与邮件排版；正式推送会在每天 19:00 发送。',
      summaryError: null,
      feedErrors: [],
    };
    return this.deps.mailer.send({
      subject: `ReadHub · 测试邮件 · ${view.dateLabel}`,
      html: renderHtml(view),
      text: renderText(view),
    });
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

    if (!mailConfigured(this.deps.env) || !this.deps.mailer) {
      checks.push({
        name: 'smtp',
        level: 'error',
        detail: 'not configured: SMTP_USER / SMTP_PASS / MAIL_FROM are required',
      });
    } else {
      try {
        await this.deps.mailer.verify();
        checks.push({ name: 'smtp', level: 'ok', detail: `verified ${this.deps.env.smtp.host}:${this.deps.env.smtp.port}` });
      } catch (error) {
        checks.push({ name: 'smtp', level: 'error', detail: (error as Error).message });
      }
    }

    checks.push({
      name: 'llm',
      level: llmConfigured(this.deps.env) ? 'ok' : 'warn',
      detail: llmConfigured(this.deps.env)
        ? `${this.deps.env.llm.model} @ ${this.deps.env.llm.baseUrl} (key present; live call not executed)`
        : 'LLM_API_KEY not set; digest will fall back to a plain list',
    });

    const last = this.deps.store.latestDigest();
    checks.push({
      name: 'database',
      level: 'ok',
      detail: `pending=${this.deps.store.countPending()}, lastDigest=${last?.finishedAt ?? 'never'}`,
    });

    return { ok: checks.every((check) => check.level !== 'error'), checks };
  }

  status(): ServiceStatus {
    return {
      lastIngestAt: this.lastIngestAt,
      lastDigestAt: this.deps.store.lastSuccessfulDigestAt(),
      pending: this.deps.store.countPending(),
      digestRunning: this.digestRunning,
      feeds: this.deps.store.feedStates().filter((state) => this.feedNames.has(state.feedKey)).map((state) => ({
        key: state.feedKey,
        name: this.feedNames.get(state.feedKey) ?? state.feedKey,
        lastError: state.lastError,
        lastSuccessAt: state.lastSuccessAt,
        itemCount: state.itemCount,
      })),
      mailConfigured: mailConfigured(this.deps.env),
      llmConfigured: llmConfigured(this.deps.env),
    };
  }

  listItems(since: string | null, limit: number): ReturnType<Store['itemsSince']> {
    return this.deps.store.itemsSince(since, limit);
  }

  searchItems(query: string, limit: number): ReturnType<Store['searchItems']> {
    return this.deps.store.searchItems(query, limit);
  }

  latestDigestForApi(): Record<string, unknown> | null {    const digest = this.deps.store.latestDigest();
    if (!digest) return null;
    let items: unknown = [];
    if (digest.itemsJson) {
      try {
        items = JSON.parse(digest.itemsJson);
      } catch {
        items = [];
      }
    }
    return {
      id: digest.id,
      sent_at: digest.finishedAt,
      subject: digest.subject,
      summary: digest.summary,
      item_count: digest.itemCount,
      items,
    };
  }
}
