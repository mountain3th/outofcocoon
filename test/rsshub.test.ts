import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createServer, type Server } from 'node:http';
import { test } from 'node:test';
import { buildFeedUrl, checkZhihuCookie, fetchFeed, HttpError } from '../src/rsshub.js';
import { createLogger } from '../src/logger.js';

const xml = readFileSync(new URL('./fixtures/feed.xml', import.meta.url), 'utf8');
const log = createLogger('error');

function listen(handler: Parameters<typeof createServer>[1]): Promise<{ server: Server; base: string }> {
  return new Promise((resolve) => {
    const server = createServer(handler);
    server.listen(0, '127.0.0.1', () => {
      const address = server.address();
      if (!address || typeof address === 'string') throw new Error('no port');
      resolve({ server, base: `http://127.0.0.1:${address.port}` });
    });
  });
}

test('buildFeedUrl supports all zhihu sources', () => {
  assert.equal(
    buildFeedUrl('http://rsshub:1200', 'xiao-peng-61-47', 'activities'),
    'http://rsshub:1200/zhihu/people/activities/xiao-peng-61-47',
  );
  assert.equal(
    buildFeedUrl('http://rsshub:1200/', 'xiao-peng-61-47', 'answers'),
    'http://rsshub:1200/zhihu/people/answers/xiao-peng-61-47',
  );
  assert.equal(
    buildFeedUrl('http://rsshub:1200', 'xiao-peng-61-47', 'posts'),
    'http://rsshub:1200/zhihu/posts/people/xiao-peng-61-47',
  );
  assert.equal(
    buildFeedUrl('http://rsshub:1200', 'xiao-peng-61-47', 'pins'),
    'http://rsshub:1200/zhihu/people/pins/xiao-peng-61-47',
  );
});

test('fetchFeed parses RSSHub output', async () => {
  const { server, base } = await listen((_req, res) => {
    res.writeHead(200, { 'Content-Type': 'application/rss+xml' });
    res.end(xml);
  });
  try {
    const feed = await fetchFeed(`${base}/zhihu/people/activities/x`, { attempts: 1, log });
    assert.equal(feed.title, '派大星皮皮的知乎动态');
    assert.equal(feed.items.length, 5);
    assert.match(feed.items[0]?.title ?? '', /美股三大指数/);
    assert.match(feed.items[0]?.content ?? '', /回答正文/);
  } finally {
    server.close();
  }
});

test('fetchFeed retries 5xx and surfaces the final error', async () => {
  let calls = 0;
  const { server, base } = await listen((_req, res) => {
    calls += 1;
    if (calls < 3) {
      res.writeHead(500);
      res.end('boom');
      return;
    }
    res.writeHead(200, { 'Content-Type': 'application/rss+xml' });
    res.end(xml);
  });
  try {
    const feed = await fetchFeed(`${base}/feed`, {
      attempts: 3,
      retryDelaysMs: [5, 5],
      log,
    });
    assert.equal(calls, 3);
    assert.equal(feed.items.length, 5);
  } finally {
    server.close();
  }
});

test('fetchFeed does not retry 404', async () => {
  let calls = 0;
  const { server, base } = await listen((_req, res) => {
    calls += 1;
    res.writeHead(404);
    res.end('not found');
  });
  try {
    await assert.rejects(
      () => fetchFeed(`${base}/feed`, { attempts: 3, retryDelaysMs: [5, 5], log }),
      (error: unknown) => error instanceof HttpError && error.status === 404,
    );
    assert.equal(calls, 1);
  } finally {
    server.close();
  }
});

test('fetchFeed rejects cloudflare HTML challenges', async () => {
  const { server, base } = await listen((_req, res) => {
    res.writeHead(403, { 'Content-Type': 'text/html' });
    res.end('<html><title>Just a moment...</title></html>');
  });
  try {
    await assert.rejects(
      () => fetchFeed(`${base}/feed`, { attempts: 1, log }),
      (error: unknown) => error instanceof HttpError && error.status === 403,
    );
  } finally {
    server.close();
  }
});

test('checkZhihuCookie reads the RSSHub api route', async () => {
  const { server, base } = await listen((_req, res) => {
    res.writeHead(200, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify({ code: 0 }));
  });
  try {
    const result = await checkZhihuCookie(base, 2000);
    assert.equal(result.valid, true);
    assert.equal(result.configured, true);
  } finally {
    server.close();
  }
});
