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
  } finally {
    store.close();
  }
});

test('baseline items are not pending and sent items are excluded', () => {
  const store = new Store(openDatabase(':memory:'));
  try {
    store.upsertItem(item({ id: 'old', canonicalUrl: 'https://www.zhihu.com/p/1' }), '2026-11-20T04:00:00.000Z', {
      baseline: true,
    });
    store.upsertItem(item({ id: 'new', canonicalUrl: 'https://www.zhihu.com/p/2' }), '2026-11-20T04:00:00.000Z');
    assert.equal(store.countPending(), 1);
    assert.equal(store.pendingItems(10)[0]?.id, 'new');

    store.markSent(['new'], 'run-1', '2026-11-20T12:00:00.000Z');
    assert.equal(store.countPending(), 0);
    assert.equal(store.markSent(['new'], 'run-1', '2026-11-20T12:00:00.000Z'), 0);
  } finally {
    store.close();
  }
});

test('digest runs track sent state and latest digest', () => {
  const store = new Store(openDatabase(':memory:'));
  try {
    const failed = store.createDigestRun();
    store.finishDigestRun(failed, 'failed', { error: 'smtp down' });
    assert.equal(store.lastDigestRun()?.status, 'failed');
    assert.equal(store.latestDigest(), null);

    const sent = store.createDigestRun();
    store.finishDigestRun(sent, 'sent', {
      itemCount: 2,
      subject: 'ReadHub',
      summary: '综述',
      itemsJson: '[]',
    });
    assert.equal(store.latestDigest()?.id, sent);
    assert.equal(store.lastSuccessfulDigestAt()?.length, 24);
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

test('cleanupStaleRuns marks running runs failed', () => {
  const store = new Store(openDatabase(':memory:'));
  try {
    store.createDigestRun();
    assert.equal(store.cleanupStaleRuns(), 1);
    assert.equal(store.lastDigestRun()?.status, 'failed');
  } finally {
    store.close();
  }
});
