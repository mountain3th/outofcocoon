import assert from 'node:assert/strict';
import { mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { parseAppConfig, parseEnv, type AppConfig } from '../src/config.js';
import { openDatabase } from '../src/db.js';
import { createLogger } from '../src/logger.js';
import { ReadHubService } from '../src/service.js';
import { Store } from '../src/store.js';

const fixture = readFileSync(new URL('./fixtures/feed.xml', import.meta.url), 'utf8');
const NOW = new Date('2026-11-20T04:00:00.000Z');
const log = createLogger('error');

const config: AppConfig = parseAppConfig({
  authors: [{ name: '派大星皮皮', zhihuId: 'xiao-peng-61-47' }],
});

function setup() {
  const dir = mkdtempSync(join(tmpdir(), 'readhub-test-'));
  const env = parseEnv({ DATA_DIR: dir });
  const store = new Store(openDatabase(':memory:'));
  const fetchImpl = (async () =>
    new Response(fixture, { status: 200, headers: { 'Content-Type': 'application/rss+xml' } })) as typeof fetch;
  const service = new ReadHubService({
    env,
    config,
    store,
    fetchImpl,
    now: () => NOW,
    log,
  });
  return {
    dir,
    env,
    store,
    service,
    cleanup: () => {
      store.close();
      rmSync(dir, { recursive: true, force: true });
    },
  };
}

test('service ingests and filters non-creation activities', async () => {
  const ctx = setup();
  try {
    const summary = await ctx.service.ingest('test');
    assert.equal(summary.feeds, 1);
    assert.equal(summary.ok, 1);
    assert.equal(summary.inserted, 4);
    assert.equal(summary.filtered, 1);
    assert.equal(ctx.store.countItems(), 4);
    assert.equal(ctx.service.status().lastIngestAt, NOW.toISOString());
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

test('service ingests newly added subscriptions', async () => {
  const dir = mkdtempSync(join(tmpdir(), 'readhub-test-'));
  const env = parseEnv({ DATA_DIR: dir });
  const store = new Store(openDatabase(':memory:'));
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
      fetchImpl,
      now: () => NOW,
      log,
    });
    await first.ingest('test');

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
      fetchImpl,
      now: () => NOW,
      log,
    });
    const summary = await second.ingest('test');
    assert.equal(summary.ok, 2);
    const added = store.itemsSince(null, 20).filter((item) => item.sourceKey === 'new-author:activities');
    assert.equal(added.length, 2);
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
