import assert from 'node:assert/strict';
import { test } from 'node:test';
import {
  allowedIncludeTypes,
  feedKeyFor,
  normalizeSubscriptionInput,
} from '../src/subscriptions.js';

test('normalizes zhihu, bilibili and rss subscription inputs', () => {
  assert.deepEqual(
    normalizeSubscriptionInput({
      platform: 'zhihu',
      name: '派大星皮皮',
      identifier: 'xiao-peng-61-47',
    }),
    {
      platform: 'zhihu',
      name: '派大星皮皮',
      identifier: 'xiao-peng-61-47',
      channel: '未分类',
      sources: ['activities'],
      includeTypes: ['answer', 'article', 'pin'],
      enabled: true,
    },
  );

  assert.deepEqual(
    normalizeSubscriptionInput({
      platform: 'bilibili',
      name: '碧诗',
      identifier: '2',
      channel: '未分类',
      sources: ['dynamic'],
    }),
    {
      platform: 'bilibili',
      name: '碧诗',
      identifier: '2',
      channel: '未分类',
      sources: ['dynamic'],
      includeTypes: ['video', 'dynamic', 'article'],
      enabled: true,
    },
  );

  assert.deepEqual(
    normalizeSubscriptionInput({
      platform: 'rss',
      name: 'Blog',
      identifier: 'https://example.com/feed.xml',
    }),
    {
      platform: 'rss',
      name: 'Blog',
      identifier: 'https://example.com/feed.xml',
      channel: '未分类',
      sources: ['rss'],
      includeTypes: [],
      enabled: true,
    },
  );
});

test('rejects invalid platform-specific identifiers and sources', () => {
  assert.throws(
    () => normalizeSubscriptionInput({ platform: 'bilibili', name: 'x', identifier: 'abc' }),
    /UID/,
  );
  assert.throws(
    () => normalizeSubscriptionInput({ platform: 'zhihu', name: 'x', identifier: 'bad id!' }),
    /知乎 ID/,
  );
  assert.throws(
    () => normalizeSubscriptionInput({ platform: 'rss', name: 'x', identifier: 'file:///etc/passwd' }),
    /http/,
  );
  assert.throws(
    () =>
      normalizeSubscriptionInput({
        platform: 'zhihu',
        name: 'x',
        identifier: 'abc',
        sources: ['dynamic'],
      }),
    /不支持来源/,
  );
  assert.throws(
    () =>
      normalizeSubscriptionInput({
        platform: 'bilibili',
        name: 'x',
        identifier: '2',
        includeTypes: ['answer'],
      }),
    /不支持内容类型/,
  );
});

test('keeps zhihu feed keys compatible and namespaces bilibili', () => {
  assert.equal(feedKeyFor('zhihu', 'xiao-peng-61-47', 'activities'), 'xiao-peng-61-47:activities');
  assert.equal(feedKeyFor('bilibili', '2', 'dynamic'), 'bilibili:2:dynamic');
  assert.equal(feedKeyFor('rss', 'https://example.com/feed.xml', 'rss'), 'rss:https://example.com/feed.xml');
  assert.deepEqual(allowedIncludeTypes('bilibili'), ['video', 'dynamic', 'article']);
});

test('parses pasted profile URLs and infers the source section', () => {
  const zhihu = normalizeSubscriptionInput({
    platform: 'zhihu',
    name: '派大星皮皮',
    identifier: 'https://www.zhihu.com/people/xiao-peng-61-47/posts?utm_source=x',
  });
  assert.equal(zhihu.identifier, 'xiao-peng-61-47');
  assert.deepEqual(zhihu.sources, ['posts']);

  const bilibili = normalizeSubscriptionInput({
    platform: 'bilibili',
    name: '呼吸菌QAQ',
    identifier: 'https://space.bilibili.com/293191032/video',
  });
  assert.equal(bilibili.identifier, '293191032');
  assert.deepEqual(bilibili.sources, ['video']);

  assert.throws(
    () =>
      normalizeSubscriptionInput({
        platform: 'zhihu',
        name: 'x',
        identifier: 'https://space.bilibili.com/293191032',
      }),
    /B站/,
  );
  assert.throws(
    () =>
      normalizeSubscriptionInput({
        platform: 'bilibili',
        name: 'x',
        identifier: 'https://www.zhihu.com/people/xiao-peng-61-47',
      }),
    /知乎/,
  );
});

test('normalizes optional subscription channel', () => {
  const withChannel = normalizeSubscriptionInput({
    platform: 'zhihu',
    name: '派大星皮皮',
    identifier: 'xiao-peng-61-47',
    channel: ' 财经 ',
  });
  assert.equal(withChannel.channel, '财经');
  const blank = normalizeSubscriptionInput({
    platform: 'zhihu',
    name: '派大星皮皮',
    identifier: 'xiao-peng-61-47',
    channel: '   ',
  });
  assert.equal(blank.channel, '未分类');
});
