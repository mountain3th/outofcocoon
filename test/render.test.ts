import assert from 'node:assert/strict';
import { test } from 'node:test';
import { escapeHtml, formatDateLabel, safeUrl, stripHtml, truncate } from '../src/html.js';
import { renderHtml, renderSubject, renderText, type DigestView } from '../src/render.js';

function view(overrides: Partial<DigestView> = {}): DigestView {
  return {
    dateLabel: '11月20日',
    generatedAt: '11-20 12:00 (Asia/Shanghai)',
    timezone: 'Asia/Shanghai',
    items: [
      {
        id: '1',
        title: '一条 <script>alert(1)</script> 标题 & 内容',
        url: 'https://www.zhihu.com/question/1/answer/2',
        type: 'answer',
        author: '派大星皮皮',
        publishedAt: '2026-11-20T03:00:00.000Z',
        excerpt: '摘要 & <b>重点</b>',
        sourceName: '派大星皮皮',
      },
    ],
    totalPending: 1,
    summary: '今日综述 <b>不是 HTML</b>。',
    summaryError: null,
    feedErrors: [],
    ...overrides,
  };
}

test('html helpers escape, strip and truncate safely', () => {
  assert.equal(escapeHtml('<a & "b">'), '&lt;a &amp; &quot;b&quot;&gt;');
  assert.equal(stripHtml('<script>bad()</script><p>Hello &amp; <b>world</b></p>'), 'Hello & world');
  assert.equal(truncate('abcdef', 4), 'abc…');
  assert.equal(truncate('中文测试', 2), '中…');
  assert.equal(safeUrl('javascript:alert(1)'), null);
  assert.equal(safeUrl('https://example.com/a'), 'https://example.com/a');
  assert.equal(formatDateLabel(new Date('2026-11-20T04:00:00.000Z'), 'Asia/Shanghai'), '11月20日');
});

test('renderSubject includes date and count', () => {
  assert.equal(renderSubject(view()), 'ReadHub · 11月20日 · 1 条新动态');
});

test('renderHtml escapes content and keeps only safe links', () => {
  const html = renderHtml(
    view({
      items: [
        {
          ...view().items[0]!,
          url: 'javascript:alert(1)',
        },
      ],
    }),
  );
  assert.ok(!html.includes('<script>alert(1)</script>'));
  assert.ok(html.includes('&lt;script&gt;alert(1)&lt;/script&gt;'));
  assert.ok(html.includes('href="#"'));
  assert.ok(!html.includes('href="javascript:'));
  assert.ok(html.includes('今日综述'));
});

test('renderText includes summary, items and failure notes', () => {
  const text = renderText(
    view({
      items: [view().items[0]!],
      feedErrors: ['派大星皮皮: timeout'],
    }),
  );
  assert.ok(text.includes('今日综述'));
  assert.ok(text.includes('[回答]'));
  assert.ok(text.includes('https://www.zhihu.com/question/1/answer/2'));
  assert.ok(text.includes('部分来源本次抓取失败'));
});

test('render handles empty digests', () => {
  const empty = view({ items: [], totalPending: 0, summary: null });
  assert.equal(renderSubject(empty), 'ReadHub · 11月20日 · 0 条新动态');
  assert.ok(renderText(empty).includes('今天没有新的更新'));
  assert.ok(renderHtml(empty).includes('今日无更新'));
});

test('render falls back when LLM is unavailable', () => {
  const text = renderText(
    view({
      summary: null,
      summaryError: 'LLM_API_KEY is not configured',
    }),
  );
  assert.ok(text.includes('LLM 综述未启用'));
});
