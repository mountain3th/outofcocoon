import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import type { AddressInfo } from 'node:net';
import { test } from 'node:test';
import { parseAppConfig, parseEnv } from '../src/config.js';
import { openDatabase } from '../src/db.js';
import { createLogger } from '../src/logger.js';
import { createHttpServer } from '../src/server.js';
import { ReadHubService } from '../src/service.js';
import { Store } from '../src/store.js';

const log = createLogger('error');
const fixture = readFileSync(new URL('./fixtures/feed.xml', import.meta.url), 'utf8');

async function setup(withToken = true, fetchImpl?: typeof fetch) {
  const env = parseEnv({
    API_TOKEN: withToken ? 'test-token' : '',
    SMTP_USER: 'a@163.com',
    SMTP_PASS: 'secret',
    MAIL_FROM: 'a@163.com',
  });
  const store = new Store(openDatabase(':memory:'));
  const config = parseAppConfig({ authors: [{ name: '派大星皮皮', zhihuId: 'xiao-peng-61-47' }] });
  const service = new ReadHubService({
    env,
    config,
    store,
    mailer: {
      async send() {
        return 'message-1';
      },
      async verify() {},
    },
    fetchImpl,
    now: () => new Date('2026-11-20T04:00:00.000Z'),
    log,
  });
  const server = createHttpServer(service, env, log);
  await new Promise<void>((resolve) => server.listen(0, '127.0.0.1', resolve));
  const port = (server.address() as AddressInfo).port;
  return {
    base: `http://127.0.0.1:${port}`,
    store,
    service,
    close: () => {
      server.close();
      store.close();
    },
  };
}

test('healthz is public and reports status', async () => {
  const ctx = await setup();
  try {
    const response = await fetch(`${ctx.base}/healthz`);
    assert.equal(response.status, 200);
    const body = (await response.json()) as { status: string; pending: number };
    assert.equal(body.status, 'ok');
    assert.equal(body.pending, 0);
  } finally {
    ctx.close();
  }
});

test('api requires bearer token', async () => {
  const ctx = await setup();
  try {
    const response = await fetch(`${ctx.base}/api/v1/digests/latest`);
    assert.equal(response.status, 401);
  } finally {
    ctx.close();
  }
});

test('latest digest returns 404 before the first send', async () => {
  const ctx = await setup();
  try {
    const response = await fetch(`${ctx.base}/api/v1/digests/latest`, {
      headers: { Authorization: 'Bearer test-token' },
    });
    assert.equal(response.status, 404);
  } finally {
    ctx.close();
  }
});

test('api returns pending items', async () => {
  const ctx = await setup();
  try {
    ctx.store.upsertItem(
      {
        id: '1',
        canonicalUrl: 'https://www.zhihu.com/p/1',
        url: 'https://www.zhihu.com/p/1',
        type: 'article',
        title: '标题',
        author: '作者',
        excerpt: '摘要',
        contentText: '正文',
        publishedAt: '2026-11-20T03:00:00.000Z',
        sourceKey: 'k',
        sourceName: '作者',
      },
      '2026-11-20T04:00:00.000Z',
    );
    const response = await fetch(`${ctx.base}/api/v1/items?limit=10`, {
      headers: { Authorization: 'Bearer test-token' },
    });
    assert.equal(response.status, 200);
    const body = (await response.json()) as { items: Array<{ title: string }> };
    assert.equal(body.items.length, 1);
    assert.equal(body.items[0]?.title, '标题');
  } finally {
    ctx.close();
  }
});

test('api returns 503 when API_TOKEN is not configured', async () => {
  const ctx = await setup(false);
  try {
    const response = await fetch(`${ctx.base}/api/v1/items`, {
      headers: { Authorization: 'Bearer anything' },
    });
    assert.equal(response.status, 503);
  } finally {
    ctx.close();
  }
});

test('overview returns status, digest and enriched items', async () => {
  const ctx = await setup();
  try {
    ctx.store.upsertItem(
      {
        id: '1',
        canonicalUrl: 'https://www.zhihu.com/p/1',
        url: 'https://www.zhihu.com/p/1',
        type: 'article',
        title: '标题',
        author: '作者',
        excerpt: '摘要',
        contentText: '正文',
        publishedAt: '2026-11-20T03:00:00.000Z',
        sourceKey: 'k',
        sourceName: '作者',
      },
      '2026-11-20T04:00:00.000Z',
    );
    const response = await fetch(`${ctx.base}/api/v1/overview?limit=10`, {
      headers: { Authorization: 'Bearer test-token' },
    });
    assert.equal(response.status, 200);
    assert.equal(response.headers.get('access-control-allow-origin'), '*');
    const body = (await response.json()) as {
      status: { pending: number; feeds: unknown[] };
      digest: unknown;
      items: Array<{ title: string; excerpt: string; sent_at: string | null }>;
    };
    assert.equal(body.status.pending, 1);
    assert.equal(body.digest, null);
    assert.equal(body.items[0]?.title, '标题');
    assert.equal(body.items[0]?.excerpt, '摘要');
    assert.equal(body.items[0]?.sent_at, null);
  } finally {
    ctx.close();
  }
});

test('cors preflight is answered without a token', async () => {
  const ctx = await setup();
  try {
    const response = await fetch(`${ctx.base}/api/v1/overview`, { method: 'OPTIONS' });
    assert.equal(response.status, 204);
    assert.equal(response.headers.get('access-control-allow-origin'), '*');
    assert.match(response.headers.get('access-control-allow-headers') ?? '', /Authorization/);
  } finally {
    ctx.close();
  }
});

test('api manages subscriptions', async () => {
  const ctx = await setup();
  const auth = { Authorization: 'Bearer test-token', 'Content-Type': 'application/json' };
  try {
    const initial = await fetch(`${ctx.base}/api/v1/subscriptions`, { headers: auth });
    assert.equal(initial.status, 200);
    const initialBody = (await initial.json()) as { subscriptions: Array<{ name: string }> };
    assert.equal(initialBody.subscriptions.length, 1);
    assert.equal(initialBody.subscriptions[0]?.name, '派大星皮皮');

    const create = await fetch(`${ctx.base}/api/v1/subscriptions`, {
      method: 'POST',
      headers: auth,
      body: JSON.stringify({
        platform: 'bilibili',
        name: '碧诗',
        identifier: '2',
        sources: ['dynamic'],
      }),
    });
    assert.equal(create.status, 201);
    const created = (await create.json()) as {
      subscription: { id: string; platform: string; name: string; sources: string[] };
    };
    assert.equal(created.subscription.platform, 'bilibili');
    assert.deepEqual(created.subscription.sources, ['dynamic']);

    const duplicate = await fetch(`${ctx.base}/api/v1/subscriptions`, {
      method: 'POST',
      headers: auth,
      body: JSON.stringify({ platform: 'bilibili', name: '重复', identifier: '2' }),
    });
    assert.equal(duplicate.status, 409);

    const invalid = await fetch(`${ctx.base}/api/v1/subscriptions`, {
      method: 'POST',
      headers: auth,
      body: JSON.stringify({ platform: 'bilibili', name: '错误', identifier: 'not-a-uid' }),
    });
    assert.equal(invalid.status, 400);

    const id = encodeURIComponent(created.subscription.id);
    const patch = await fetch(`${ctx.base}/api/v1/subscriptions/${id}`, {
      method: 'PATCH',
      headers: auth,
      body: JSON.stringify({ enabled: false }),
    });
    assert.equal(patch.status, 200);
    const patched = (await patch.json()) as { subscription: { enabled: boolean } };
    assert.equal(patched.subscription.enabled, false);

    const remove = await fetch(`${ctx.base}/api/v1/subscriptions/${id}`, {
      method: 'DELETE',
      headers: auth,
    });
    assert.equal(remove.status, 200);
    const after = await fetch(`${ctx.base}/api/v1/subscriptions`, { headers: auth });
    const afterBody = (await after.json()) as { subscriptions: unknown[] };
    assert.equal(afterBody.subscriptions.length, 1);
  } finally {
    ctx.close();
  }
});


test('refresh endpoint fetches one subscription immediately', async () => {
  const feedFetch = (async () =>
    new Response(fixture, {
      status: 200,
      headers: { 'Content-Type': 'application/rss+xml' },
    })) as typeof fetch;
  const ctx = await setup(true, feedFetch);
  try {
    const auth = { Authorization: 'Bearer test-token' };
    const list = await fetch(`${ctx.base}/api/v1/subscriptions`, { headers: auth });
    const body = (await list.json()) as { subscriptions: Array<{ id: string }> };
    const id = body.subscriptions[0]?.id;
    assert.ok(id);

    const refresh = await fetch(`${ctx.base}/api/v1/subscriptions/${id}/refresh`, {
      method: 'POST',
      headers: auth,
    });
    assert.equal(refresh.status, 200);
    const refreshBody = (await refresh.json()) as { summary: { feeds: number; ok: number; inserted: number } };
    assert.equal(refreshBody.summary.feeds, 1);
    assert.equal(refreshBody.summary.ok, 1);
    assert.equal(refreshBody.summary.inserted, 4);
    assert.equal(ctx.store.countPending(), 3);
  } finally {
    ctx.close();
  }
});

test('creating a subscription with refresh=1 fetches it immediately', async () => {
  const feedFetch = (async () =>
    new Response(fixture, {
      status: 200,
      headers: { 'Content-Type': 'application/rss+xml' },
    })) as typeof fetch;
  const ctx = await setup(true, feedFetch);
  try {
    const response = await fetch(`${ctx.base}/api/v1/subscriptions?refresh=1`, {
      method: 'POST',
      headers: { Authorization: 'Bearer test-token', 'Content-Type': 'application/json' },
      body: JSON.stringify({
        platform: 'zhihu',
        name: '新作者',
        identifier: 'new-author',
        sources: ['activities'],
      }),
    });
    assert.equal(response.status, 201);
    const body = (await response.json()) as {
      subscription: { id: string };
      refresh: { feeds: number; ok: number };
    };
    assert.equal(body.refresh.feeds, 1);
    assert.equal(body.refresh.ok, 1);
    assert.ok(body.subscription.id);
  } finally {
    ctx.close();
  }
});

test('api searches stored items by title, excerpt and author', async () => {
  const ctx = await setup();
  try {
    ctx.store.upsertItem(
      {
        id: '1',
        canonicalUrl: 'https://www.zhihu.com/p/1',
        url: 'https://www.zhihu.com/p/1',
        type: 'article',
        title: 'DeepSeek V4 解读',
        author: '派大星皮皮',
        excerpt: '关于模型能力的讨论',
        contentText: '正文内容',
        publishedAt: '2026-11-20T03:00:00.000Z',
        sourceKey: 'k',
        sourceName: '派大星皮皮',
      },
      '2026-11-20T04:00:00.000Z',
    );
    const auth = { Authorization: 'Bearer test-token' };
    const hit = await fetch(`${ctx.base}/api/v1/items?q=DeepSeek`, { headers: auth });
    assert.equal(hit.status, 200);
    const hitBody = (await hit.json()) as { items: Array<{ title: string }>; query: string };
    assert.equal(hitBody.items.length, 1);
    assert.equal(hitBody.items[0]?.title, 'DeepSeek V4 解读');
    assert.equal(hitBody.query, 'DeepSeek');

    const byExcerpt = await fetch(`${ctx.base}/api/v1/items?q=模型能力`, { headers: auth });
    const excerptBody = (await byExcerpt.json()) as { items: unknown[] };
    assert.equal(excerptBody.items.length, 1);

    const wildcard = await fetch(`${ctx.base}/api/v1/items?q=%25`, { headers: auth });
    const wildcardBody = (await wildcard.json()) as { items: unknown[] };
    assert.equal(wildcardBody.items.length, 0);
  } finally {
    ctx.close();
  }
});
