import assert from 'node:assert/strict';
import { test } from 'node:test';
import {
  canonicalizeUrl,
  cleanTitle,
  detectType,
  normalizeFeedItem,
} from '../src/normalize.js';

test('canonicalizeUrl normalizes zhihu answer/article/pin/question', () => {
  assert.equal(
    canonicalizeUrl('https://www.zhihu.com/question/123/answer/456?utm_source=x#comment'),
    'https://www.zhihu.com/question/123/answer/456',
  );
  assert.equal(canonicalizeUrl('https://zhuanlan.zhihu.com/p/789?foo=1'), 'https://www.zhihu.com/p/789');
  assert.equal(canonicalizeUrl('https://www.zhihu.com/p/789'), 'https://www.zhihu.com/p/789');
  assert.equal(canonicalizeUrl('https://www.zhihu.com/pin/42'), 'https://www.zhihu.com/pin/42');
  assert.equal(canonicalizeUrl('https://www.zhihu.com/question/42/'), 'https://www.zhihu.com/question/42');
});

test('canonicalizeUrl normalizes bilibili video, article, opus and dynamic links', () => {
  assert.equal(
    canonicalizeUrl('https://www.bilibili.com/video/BV1xx411c7mD?spm_id_from=333.999#reply'),
    'https://www.bilibili.com/video/BV1xx411c7mD',
  );
  assert.equal(
    canonicalizeUrl('https://www.bilibili.com/read/cv12345?from=search'),
    'https://www.bilibili.com/read/cv12345',
  );
  assert.equal(
    canonicalizeUrl('https://www.bilibili.com/opus/987654321'),
    'https://www.bilibili.com/opus/987654321',
  );
  assert.equal(
    canonicalizeUrl('https://t.bilibili.com/1280539199371477012?share_source=copy'),
    'https://t.bilibili.com/1280539199371477012',
  );
});

test('canonicalizeUrl strips tracking params for generic feeds', () => {
  assert.equal(
    canonicalizeUrl('https://example.com/post?id=1&utm_source=rss&fbclid=abc#top'),
    'https://example.com/post?id=1',
  );
});

test('canonicalizeUrl rejects non-http and credentialed URLs', () => {
  assert.equal(canonicalizeUrl('javascript:alert(1)'), null);
  assert.equal(canonicalizeUrl('https://user:pass@example.com/a'), null);
  assert.equal(canonicalizeUrl(undefined), null);
});

test('detectType understands zhihu paths', () => {
  assert.equal(detectType('https://www.zhihu.com/question/1/answer/2'), 'answer');
  assert.equal(detectType('https://www.zhihu.com/p/2'), 'article');
  assert.equal(detectType('https://www.zhihu.com/pin/2'), 'pin');
  assert.equal(detectType('https://www.zhihu.com/question/2'), 'question');
  assert.equal(detectType('https://example.com/p/2'), 'other');
  assert.equal(detectType('https://www.bilibili.com/video/BV1xx411c7mD'), 'video');
  assert.equal(detectType('https://www.bilibili.com/read/cv12345'), 'article');
  assert.equal(detectType('https://www.bilibili.com/opus/987654321'), 'dynamic');
  assert.equal(detectType('https://t.bilibili.com/1280539199371477012'), 'dynamic');
});

test('cleanTitle removes RSSHub action prefix and pin body', () => {
  assert.equal(
    cleanTitle('派大星皮皮回答了问题: 11 月 19 日美股三大指数集体收跌，怎样解读？', '派大星皮皮'),
    '11 月 19 日美股三大指数集体收跌，怎样解读？',
  );
  assert.equal(
    cleanTitle('派大星皮皮发布了想法: 持有高股息很稳？<br /><p>最近持有高股息的朋友非常舒服。</p>', '派大星皮皮'),
    '持有高股息很稳？',
  );
  assert.equal(cleanTitle('普通标题', '别人'), '普通标题');
});

test('normalizeFeedItem produces a stable normalized item', () => {
  const seenAt = new Date('2026-11-20T04:00:00.000Z');
  const result = normalizeFeedItem(
    {
      title: '派大星皮皮回答了问题: 如何看待今日行情？',
      link: 'https://www.zhihu.com/question/1002/answer/2002?utm_source=rss',
      guid: 'abc',
      pubDate: 'Thu, 19 Nov 2026 11:55:07 GMT',
      content: '<p>第一段 &amp; 内容。</p><p>第二段。</p>',
    },
    {
      sourceKey: 'xiao-peng-61-47:activities',
      sourceName: '派大星皮皮',
      seenAt,
    },
  );
  assert.equal(result.ok, true);
  if (!result.ok) return;
  const item = result.item;
  assert.equal(item.canonicalUrl, 'https://www.zhihu.com/question/1002/answer/2002');
  assert.equal(item.type, 'answer');
  assert.equal(item.title, '如何看待今日行情？');
  assert.equal(item.author, '派大星皮皮');
  assert.equal(item.publishedAt, '2026-11-19T11:55:07.000Z');
  assert.match(item.excerpt, /第一段 & 内容。/);
  const again = normalizeFeedItem(
    { link: 'https://www.zhihu.com/question/1002/answer/2002' },
    { sourceKey: 'x', sourceName: 'x' },
  );
  assert.equal(again.ok, true);
  if (again.ok) assert.equal(again.item.id, item.id);
});

test('normalizeFeedItem rejects missing links and clamps future dates', () => {
  const missing = normalizeFeedItem({ title: 'x' }, { sourceKey: 'k', sourceName: 'n' });
  assert.equal(missing.ok, false);

  const seenAt = new Date('2026-11-20T04:00:00.000Z');
  const future = normalizeFeedItem(
    { title: 'future', link: 'https://example.com/a', isoDate: '2027-01-01T00:00:00.000Z' },
    { sourceKey: 'k', sourceName: 'n', seenAt },
  );
  assert.equal(future.ok, true);
  if (future.ok) assert.equal(future.item.publishedAt, seenAt.toISOString());
});
