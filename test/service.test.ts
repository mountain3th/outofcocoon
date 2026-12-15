import assert from 'node:assert/strict';
import { existsSync, mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { join } from 'node:path';
import { test } from 'node:test';
import { parseAppConfig, parseEnv, type AppConfig } from '../src/config.js';
import { openDatabase } from '../src/db.js';
import { createLogger } from '../src/logger.js';
import type { Mailer, OutgoingMail } from '../src/mailer.js';
import { ReadHubService } from '../src/service.js';
import { Store } from '../src/store.js';

const fixture = readFileSync(new URL('./fixtures/feed.xml', import.meta.url), 'utf8');
const NOW = new Date('2026-11-20T04:00:00.000Z');
const log = createLogger('error');

const config: AppConfig = parseAppConfig({
  authors: [{ name: '派大星皮皮', zhihuId: 'xiao-peng-61-47' }],
});

function setup(options: { mailerFails?: boolean } = {}) {
  const dir = mkdtempSync(join(process.cwd(), 'data', 'test-'));
  const env = parseEnv({
    SMTP_USER: 'a@163.com',
    SMTP_PASS: 'secret',
    MAIL_FROM: 'a@163.com',
    LLM_API_KEY: 'test-key',
    DATA_DIR: dir,
  });
  const store = new Store(openDatabase(':memory:'));
  const sent: OutgoingMail[] = [];
  const mailer: Mailer = {
    async send(mail) {
      if (options.mailerFails) throw new Error('smtp down');
      sent.push(mail);
      return 'message-1';
    },
    async verify() {},
  };
  const fetchImpl = (async () =>
    new Response(fixture, { status: 200, headers: { 'Content-Type': 'application/rss+xml' } })) as typeof fetch;
  const service = new ReadHubService({
    env,
    config,
    store,
    mailer,
    fetchImpl,
    now: () => NOW,
    log,
  });
  return {
    dir,
    env,
    store,
    service,
    sent,
    cleanup: () => {
      store.close();
      rmSync(dir, { recursive: true, force: true });
    },
  };
}

test('service ingests, baselines old items and filters non-creation activities', async () => {
  const ctx = setup();
  try {
    const summary = await ctx.service.ingest('test');
    assert.equal(summary.feeds, 1);
    assert.equal(summary.ok, 1);
    assert.equal(summary.inserted, 4);
    assert.equal(summary.filtered, 1);
    assert.equal(ctx.store.countPending(), 3);

    const old = ctx.store.itemsSince(null, 10).find((item) => item.title.includes('很久以前'));
    assert.equal(old?.sentAt, 'baseline');
  } finally {
    ctx.cleanup();
  }
});

test('service dry-run writes an outbox without changing state', async () => {
  const ctx = setup();
  try {
    await ctx.service.ingest('test');
    const outcome = await ctx.service.runDigest({ dryRun: true, noLlm: true });
    assert.equal(outcome.status, 'dry_run');
    assert.equal(outcome.itemCount, 3);
    assert.ok(outcome.outbox);
    assert.ok(existsSync(outcome.outbox.html));
    assert.ok(existsSync(outcome.outbox.text));
    const html = readFileSync(outcome.outbox.html, 'utf8');
    assert.ok(html.includes('ReadHub'));
    assert.equal(ctx.store.countPending(), 3);
    assert.equal(ctx.sent.length, 0);
  } finally {
    ctx.cleanup();
  }
});

test('service sends once, marks items sent, then skips', async () => {
  const ctx = setup();
  try {
    await ctx.service.ingest('test');
    const first = await ctx.service.runDigest({ noLlm: true, trigger: 'test' });
    assert.equal(first.status, 'sent');
    assert.equal(first.itemCount, 3);
    assert.match(first.subject ?? '', /3 条新动态/);
    assert.equal(ctx.sent.length, 1);
    assert.equal(ctx.store.countPending(), 0);
    assert.match(ctx.sent[0]?.text ?? '', /阅读原文|https:\/\/www\.zhihu\.com/);

    const second = await ctx.service.runDigest({ noLlm: true });
    assert.equal(second.status, 'skipped');
    assert.equal(ctx.sent.length, 1);

    const api = ctx.service.latestDigestForApi();
    assert.equal(api?.item_count, 3);
    assert.equal((api?.items as unknown[]).length, 3);
  } finally {
    ctx.cleanup();
  }
});

test('service keeps items pending when SMTP fails', async () => {
  const ctx = setup({ mailerFails: true });
  try {
    await ctx.service.ingest('test');
    const outcome = await ctx.service.runDigest({ noLlm: true });
    assert.equal(outcome.status, 'failed');
    assert.match(outcome.error ?? '', /smtp down/);
    assert.equal(ctx.store.countPending(), 3);
    assert.equal(ctx.service.retryNeeded(), true);
    assert.equal(ctx.store.lastDigestRun()?.status, 'failed');
  } finally {
    ctx.cleanup();
  }
});

test('service records feed failures without throwing', async () => {
  const ctx = setup();
  try {
    const failingFetch = (async () => {
      throw new Error('network down');
    }) as typeof fetch;
    const service = new ReadHubService({
      env: ctx.env,
      config,
      store: ctx.store,
      mailer: undefined,
      fetchImpl: failingFetch,
      now: () => NOW,
      log,
    });
    const summary = await service.ingest('test');
    assert.equal(summary.failed, 1);
    assert.equal(summary.ok, 0);
    assert.equal(service.status().feeds[0]?.lastError?.includes('network down'), true);
  } finally {
    ctx.cleanup();
  }
});

test('service sends an empty digest when configured', async () => {
  const ctx = setup();
  try {
    const emptyConfig = { ...config, sendWhenEmpty: true };
    const service = new ReadHubService({
      env: ctx.env,
      config: emptyConfig,
      store: ctx.store,
      mailer: {
        async send() {
          return 'message-empty';
        },
        async verify() {},
      },
      now: () => NOW,
      log,
    });
    const outcome = await service.runDigest({ noLlm: true });
    assert.equal(outcome.status, 'sent');
    assert.equal(outcome.itemCount, 0);
    assert.match(outcome.subject ?? '', /0 条新动态/);
  } finally {
    ctx.cleanup();
  }
});

test('service baselines old items for a newly added feed', async () => {
  const dir = mkdtempSync(join(process.cwd(), 'data', 'test-'));
  const env = parseEnv({
    SMTP_USER: 'a@163.com',
    SMTP_PASS: 'secret',
    MAIL_FROM: 'a@163.com',
    DATA_DIR: dir,
  });
  const store = new Store(openDatabase(':memory:'));
  const mailer: Mailer = {
    async send() {
      return 'message-1';
    },
    async verify() {},
  };
  const newAuthorFeed = `<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0">
  <channel>
    <title>新作者的知乎动态</title>
    <item>
      <title>新作者回答了问题: 新鲜回答</title>
      <link>https://www.zhihu.com/question/9001/answer/9001</link>
      <guid>https://www.zhihu.com/question/9001/answer/9001</guid>
      <pubDate>Fri, 20 Nov 2026 02:00:00 GMT</pubDate>
      <description><![CDATA[<p>24 小时内。</p>]]></description>
    </item>
    <item>
      <title>新作者回答了问题: 旧回答</title>
      <link>https://www.zhihu.com/question/9002/answer/9002</link>
      <guid>https://www.zhihu.com/question/9002/answer/9002</guid>
      <pubDate>Wed, 18 Nov 2026 02:00:00 GMT</pubDate>
      <description><![CDATA[<p>超过 24 小时。</p>]]></description>
    </item>
  </channel>
</rss>`;
  const fetchImpl = (async (input: string | URL | Request) => {
    const url = String(input);
    return new Response(url.includes('new-author') ? newAuthorFeed : fixture, {
      status: 200,
      headers: { 'Content-Type': 'application/rss+xml' },
    });
  }) as typeof fetch;
  const baseAuthor = { name: '派大星皮皮', zhihuId: 'xiao-peng-61-47' };

  try {
    const first = new ReadHubService({
      env,
      config: parseAppConfig({ authors: [baseAuthor] }),
      store,
      mailer,
      fetchImpl,
      now: () => NOW,
      log,
    });
    await first.ingest('test');
    assert.equal((await first.runDigest({ noLlm: true })).status, 'sent');
    assert.equal(store.countPending(), 0);

    store.createSubscription({
      platform: 'zhihu',
      name: '新作者',
      identifier: 'new-author',
      sources: ['activities'],
      includeTypes: ['answer', 'article', 'pin'],
      enabled: true,
    });
    const second = new ReadHubService({
      env,
      config: parseAppConfig({ authors: [baseAuthor, { name: '新作者', zhihuId: 'new-author' }] }),
      store,
      mailer,
      fetchImpl,
      now: () => NOW,
      log,
    });
    const summary = await second.ingest('test');
    assert.equal(summary.ok, 2);
    assert.equal(store.countPending(), 1);

    const added = store.itemsSince(null, 20).filter((item) => item.sourceKey === 'new-author:activities');
    assert.equal(added.length, 2);
    assert.equal(added.find((item) => item.title.includes('旧回答'))?.sentAt, 'baseline');
    assert.equal(added.find((item) => item.title.includes('新鲜回答'))?.sentAt, null);
  } finally {
    store.close();
    rmSync(dir, { recursive: true, force: true });
  }
});

test('service refreshes a single subscription immediately', async () => {
  const ctx = setup();
  try {
    const subscription = ctx.store.listSubscriptions()[0];
    assert.ok(subscription);
    const summary = await ctx.service.refreshSubscription(subscription.id);
    assert.equal(summary?.feeds, 1);
    assert.equal(summary?.ok, 1);
    assert.equal(summary?.inserted, 4);
    assert.equal(ctx.service.status().lastIngestAt, null);
    assert.equal(await ctx.service.refreshSubscription('missing-id'), null);
  } finally {
    ctx.cleanup();
  }
});
