import assert from 'node:assert/strict';
import { test } from 'node:test';
import { createLogger } from '../src/logger.js';
import { buildUserPrompt, extractJsonObject, summarizeItems } from '../src/llm.js';

const log = createLogger('error');
const settings = {
  baseUrl: 'https://llm.example/v1',
  model: 'test-model',
  apiKey: 'test-key',
};

function jsonResponse(content: string, status = 200): Response {
  return new Response(JSON.stringify({ choices: [{ message: { content } }] }), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

test('extractJsonObject handles fenced JSON and prose around it', () => {
  assert.deepEqual(extractJsonObject('```json\n{"summary":"你好"}\n```'), { summary: '你好' });
  assert.deepEqual(extractJsonObject('说明文字 {"summary":"含 { 花括号 } 的文本"} 结束'), {
    summary: '含 { 花括号 } 的文本',
  });
  assert.equal(extractJsonObject('没有 JSON'), null);
});

test('summarizeItems returns a summary and sends a well-formed request', async () => {
  let seenUrl = '';
  let seenBody: Record<string, unknown> = {};
  const fetchImpl = (async (url: string | URL | Request, init?: RequestInit) => {
    seenUrl = String(url);
    seenBody = JSON.parse(String(init?.body));
    return jsonResponse('{"summary":"今天的内容围绕美股流动性与A股分化展开。"}');
  }) as typeof fetch;

  const result = await summarizeItems(
    [
      {
        id: '1',
        author: '派大星皮皮',
        type: 'answer',
        title: '如何看待美股大跌？',
        publishedAt: '2026-11-20T03:00:00.000Z',
        text: '流动性收紧是核心原因。',
      },
    ],
    settings,
    { fetchImpl, log },
  );
  assert.equal(result.error, null);
  assert.match(result.summary ?? '', /流动性/);
  assert.equal(seenUrl, 'https://llm.example/v1/chat/completions');
  assert.equal(seenBody.model, 'test-model');
});

test('summarizeItems falls back to prose when provider ignores JSON instruction', async () => {
  const fetchImpl = (async () =>
    jsonResponse('今天作者主要讨论了美股流动性收紧与A股资金面的分化，整体偏谨慎。')) as typeof fetch;
  const result = await summarizeItems(
    [
      {
        id: '1',
        author: 'a',
        type: 'pin',
        title: 't',
        publishedAt: '2026-11-20T03:00:00.000Z',
        text: 'body',
      },
    ],
    settings,
    { fetchImpl, log },
  );
  assert.equal(result.error, null);
  assert.match(result.summary ?? '', /流动性/);
});

test('summarizeItems reports 401 without retrying', async () => {
  let calls = 0;
  const fetchImpl = (async () => {
    calls += 1;
    return new Response('{"error":"Invalid credential"}', { status: 401 });
  }) as typeof fetch;
  const result = await summarizeItems(
    [
      {
        id: '1',
        author: 'a',
        type: 'answer',
        title: 't',
        publishedAt: '2026-11-20T03:00:00.000Z',
        text: 'body',
      },
    ],
    settings,
    { fetchImpl, log },
  );
  assert.equal(result.summary, null);
  assert.match(result.error ?? '', /401/);
  assert.equal(calls, 1);
});

test('summarizeItems reports 402 without retrying', async () => {
  let calls = 0;
  const fetchImpl = (async () => {
    calls += 1;
    return new Response('{"error":{"type":"invalid_request_error","message":"Insufficient balance"}}', {
      status: 402,
    });
  }) as typeof fetch;
  const result = await summarizeItems(
    [
      {
        id: '1',
        author: 'a',
        type: 'answer',
        title: 't',
        publishedAt: '2026-11-20T03:00:00.000Z',
        text: 'body',
      },
    ],
    settings,
    { fetchImpl, log },
  );
  assert.equal(result.summary, null);
  assert.match(result.error ?? '', /402/);
  assert.equal(calls, 1);
});

test('summarizeItems reports missing API key without network', async () => {
  const fetchImpl = (async () => {
    throw new Error('should not be called');
  }) as typeof fetch;
  const result = await summarizeItems([], settings, { fetchImpl, log });
  assert.equal(result.summary, null);
  assert.equal(result.error, 'no items');

  const noKey = await summarizeItems(
    [
      {
        id: '1',
        author: 'a',
        type: 'answer',
        title: 't',
        publishedAt: '2026-11-20T03:00:00.000Z',
        text: 'body',
      },
    ],
    { ...settings, apiKey: undefined },
    { fetchImpl, log },
  );
  assert.equal(noKey.summary, null);
  assert.match(noKey.error ?? '', /not configured/);
});

test('buildUserPrompt truncates long item text', () => {
  const prompt = buildUserPrompt(
    [
      {
        id: '1',
        author: 'a',
        type: 'answer',
        title: 't',
        publishedAt: '2026-11-20T03:00:00.000Z',
        text: 'x'.repeat(5000),
      },
    ],
    100,
    new Date('2026-11-20T04:00:00.000Z'),
  );
  assert.ok(prompt.includes('2026-11-20'));
  assert.ok(prompt.length < 1000);
});
