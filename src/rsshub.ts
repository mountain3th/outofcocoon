import Parser from 'rss-parser';
import type { SourceKind } from './config.js';
import type { BilibiliSource } from './subscriptions.js';
import type { FeedItemInput } from './normalize.js';
import { withRetry } from './retry.js';
import { logger as defaultLogger, type Logger } from './logger.js';

export class HttpError extends Error {
  constructor(
    message: string,
    readonly status: number,
    readonly bodySnippet: string,
  ) {
    super(message);
    this.name = 'HttpError';
  }
}

export interface FeedResult {
  title: string;
  items: FeedItemInput[];
  xmlBytes: number;
}

export interface FetchFeedOptions {
  fetchImpl?: typeof fetch;
  timeoutMs?: number;
  attempts?: number;
  retryDelaysMs?: number[];
  log?: Logger;
}

const parser = new Parser({
  timeout: 20_000,
  headers: {
    'User-Agent': 'ReadHub/0.1 (+https://github.com/DIYgod/RSSHub)',
    Accept: 'application/rss+xml, application/xml, text/xml, */*',
  },
  customFields: {
    item: [['content:encoded', 'contentEncoded']],
  },
});

export function buildFeedUrl(baseUrl: string, zhihuId: string, source: SourceKind): string {
  const base = baseUrl.replace(/\/+$/, '');
  const id = encodeURIComponent(zhihuId);
  switch (source) {
    case 'activities':
      return `${base}/zhihu/people/activities/${id}`;
    case 'answers':
      return `${base}/zhihu/people/answers/${id}`;
    case 'posts':
      return `${base}/zhihu/posts/people/${id}`;
    case 'pins':
      return `${base}/zhihu/people/pins/${id}`;
  }
}

export function buildBilibiliFeedUrl(baseUrl: string, uid: string, source: BilibiliSource): string {
  const base = baseUrl.replace(/\/+$/, '');
  const id = encodeURIComponent(uid);
  switch (source) {
    case 'dynamic':
      return `${base}/bilibili/user/dynamic/${id}`;
    case 'video':
      return `${base}/bilibili/user/video/${id}`;
    case 'article':
      return `${base}/bilibili/user/article/${id}`;
  }
}

function retryable(error: unknown): boolean {
  if (error instanceof HttpError) return error.status === 429 || error.status >= 500;
  return true;
}

export async function fetchFeed(url: string, options: FetchFeedOptions = {}): Promise<FeedResult> {
  const fetchImpl = options.fetchImpl ?? fetch;
  const timeoutMs = options.timeoutMs ?? 20_000;
  const log = options.log ?? defaultLogger;

  const body = await withRetry(
    async () => {
      const response = await fetchImpl(url, {
        headers: {
          'User-Agent': 'ReadHub/0.1',
          Accept: 'application/rss+xml, application/xml, text/xml, */*',
        },
        signal: AbortSignal.timeout(timeoutMs),
        redirect: 'follow',
      });
      const text = await response.text();
      if (!response.ok) {
        throw new HttpError(
          `RSSHub returned HTTP ${response.status} for ${url}`,
          response.status,
          text.slice(0, 300).replace(/\s+/g, ' '),
        );
      }
      return text;
    },
    {
      attempts: options.attempts ?? 3,
      delaysMs: options.retryDelaysMs ?? [1000, 5000],
      shouldRetry: retryable,
      label: `fetch ${url}`,
      log,
    },
  );

  if (!/<(rss|feed|rdf:RDF)[\s>]/i.test(body)) {
    throw new Error(`response is not RSS/Atom (${body.slice(0, 160).replace(/\s+/g, ' ')})`);
  }

  try {
    const parsed = await parser.parseString(body);
    const items: FeedItemInput[] = (parsed.items ?? []).map((item) => {
      const extra = item as unknown as Record<string, string | undefined>;
      return {
        title: item.title,
        link: item.link,
        guid: item.guid,
        isoDate: item.isoDate,
        pubDate: item.pubDate,
        content: extra.contentEncoded ?? item.content,
        contentSnippet: item.contentSnippet,
        summary: item.summary,
        creator: item.creator,
        author: extra.author,
      };
    });
    return { title: parsed.title ?? '', items, xmlBytes: Buffer.byteLength(body) };
  } catch (error) {
    throw new Error(`failed to parse feed ${url}: ${(error as Error).message}`);
  }
}

export interface HealthResult {
  ok: boolean;
  status: number | null;
  error?: string;
}

export async function checkRsshub(baseUrl: string, timeoutMs = 5000): Promise<HealthResult> {
  try {
    const response = await fetch(`${baseUrl.replace(/\/+$/, '')}/healthz`, {
      signal: AbortSignal.timeout(timeoutMs),
      headers: { 'User-Agent': 'ReadHub/0.1' },
    });
    return { ok: response.ok, status: response.status };
  } catch (error) {
    return { ok: false, status: null, error: (error as Error).message };
  }
}

export interface CookieCheckResult {
  configured: boolean;
  valid: boolean;
  detail: string;
}

export async function checkZhihuCookie(baseUrl: string, timeoutMs = 15_000): Promise<CookieCheckResult> {
  try {
    const response = await fetch(`${baseUrl.replace(/\/+$/, '')}/api/zhihu/check-cookie`, {
      signal: AbortSignal.timeout(timeoutMs),
      headers: { 'User-Agent': 'ReadHub/0.1', Accept: 'application/json' },
    });
    const text = await response.text();
    if (!response.ok) {
      return {
        configured: false,
        valid: false,
        detail: `HTTP ${response.status}: ${text.slice(0, 160)}`,
      };
    }
    const parsed = JSON.parse(text) as { code?: number };
    if (parsed.code === -1) {
      return {
        configured: false,
        valid: false,
        detail: 'ZHIHU_COOKIES is missing/invalid; export d_c0 and __zse_ck from a logged-in browser',
      };
    }
    return { configured: true, valid: parsed.code === 0, detail: `code=${parsed.code}` };
  } catch (error) {
    return { configured: false, valid: false, detail: (error as Error).message };
  }
}
