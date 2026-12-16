import assert from 'node:assert/strict';
import { test } from 'node:test';
import { openDatabase } from '../src/db.js';
import type { NormalizedItem } from '../src/normalize.js';
import { Store } from '../src/store.js';

function item(overrides: Partial<NormalizedItem> = {}): NormalizedItem {
  const canonicalUrl = overrides.canonicalUrl ?? 'https://www.zhihu.com/question/1/answer/2';
  return {
    id: overrides.id ?? 'id-1',
    canonicalUrl,
    url: canonicalUrl,
    type: 'answer',
    title: '标题',
    author: '作者',
    excerpt: '摘要',
    contentText: '正文',
    publishedAt: '2026-11-20T03:00:00.000Z',
    sourceKey: 'author:activities',
    sourceName: '作者',
    ...overrides,
  };
}

test('Store deduplicates by canonical URL and keeps first_seen_at', () => {
  const store = new Store(openDatabase(':memory:'));
  try {
    assert.equal(store.upsertItem(item(), '2026-11-20T04:00:00.000Z'), 'inserted');
    assert.equal(
      store.upsertItem(item({ title: '新标题' }), '2026-11-20T05:00:00.000Z'),
      'updated',
    );
    const items = store.itemsSince(null, 10);
    assert.equal(items.length, 1);
    assert.equal(items[0]?.title, '新标题');
    assert.equal(items[0]?.firstSeenAt, '2026-11-20T04:00:00.000Z');
    assert.equal(store.countItems(), 1);
  } finally {
    store.close();
  }
});

test('Store searches and deletes items by source key', () => {
  const store = new Store(openDatabase(':memory:'));
  try {
    store.upsertItem(item({ id: 'a', canonicalUrl: 'https://www.zhihu.com/p/1', title: 'DeepSeek 解读' }), '2026-11-20T04:00:00.000Z');
    store.upsertItem(
      item({ id: 'b', canonicalUrl: 'https://www.zhihu.com/p/2', sourceKey: 'other:activities', author: '其他作者' }),
      '2026-11-20T04:00:00.000Z',
    );
    assert.equal(store.searchItems('DeepSeek', 10).length, 1);
    assert.equal(store.searchItems('其他作者', 10).length, 1);
    assert.equal(store.deleteItemsBySourceKeys(['author:activities']), 1);
    assert.equal(store.countItems(), 1);
  } finally {
    store.close();
  }
});

test('feed state records failures and clears them on success', () => {
  const store = new Store(openDatabase(':memory:'));
  try {
    store.recordFeedFailure('a:activities', 'http://rsshub/a', 'boom', '2026-11-20T04:00:00.000Z');
    assert.equal(store.feedStates()[0]?.lastError, 'boom');
    store.recordFeedSuccess('a:activities', 'http://rsshub/a', 3, '2026-11-20T05:00:00.000Z');
    const state = store.feedStates()[0];
    assert.equal(state?.lastError, null);
    assert.equal(state?.itemCount, 3);
    assert.equal(state?.lastSuccessAt, '2026-11-20T05:00:00.000Z');
  } finally {
    store.close();
  }
});
