import { createHash } from 'node:crypto';
import type { ItemType } from './config.js';
import { decodeEntities, stripHtml, truncate } from './html.js';

export interface FeedItemInput {
  title?: string;
  link?: string;
  guid?: string;
  isoDate?: string;
  pubDate?: string;
  content?: string;
  contentSnippet?: string;
  summary?: string;
  creator?: string;
  author?: string;
  [key: string]: unknown;
}

export interface NormalizeOptions {
  sourceKey: string;
  sourceName: string;
  fallbackAuthor?: string;
  seenAt?: Date;
  maxContentChars?: number;
}

export interface NormalizedItem {
  id: string;
  canonicalUrl: string;
  url: string;
  type: ItemType;
  title: string;
  author: string;
  excerpt: string;
  contentText: string;
  publishedAt: string;
  sourceKey: string;
  sourceName: string;
  guid?: string;
}

export type NormalizeResult = { ok: true; item: NormalizedItem } | { ok: false; reason: string };

const ZHIHU_HOST = /(^|\.)zhihu\.com$/i;
const BILIBILI_HOST = /(^|\.)bilibili\.com$/i;
const TRACKING_PARAMS = [/^utm_/i, /^spm$/i, /^fbclid$/i, /^gclid$/i, /^yclid$/i];

function cleanGenericUrl(url: URL): string {
  for (const key of [...url.searchParams.keys()]) {
    if (TRACKING_PARAMS.some((pattern) => pattern.test(key))) url.searchParams.delete(key);
  }
  url.hash = '';
  return url.toString();
}

export function canonicalizeUrl(input: string | undefined | null): string | null {
  if (!input) return null;
  let url: URL;
  try {
    url = new URL(input.trim());
  } catch {
    return null;
  }
  if (url.protocol !== 'http:' && url.protocol !== 'https:') return null;
  if (url.username || url.password) return null;

  const host = url.hostname.toLowerCase();
  const path = url.pathname.replace(/\/+$/, '');

  if (host === 't.bilibili.com') {
    const dynamic = path.match(/^\/(\d+)$/);
    if (dynamic) return `https://t.bilibili.com/${dynamic[1]}`;
    return cleanGenericUrl(url);
  }

  if (BILIBILI_HOST.test(host)) {
    const bv = path.match(/^\/video\/(BV[0-9A-Za-z]+)/i);
    if (bv) return `https://www.bilibili.com/video/${bv[1]}`;
    const av = path.match(/^\/video\/av(\d+)/i);
    if (av) return `https://www.bilibili.com/video/av${av[1]}`;
    const read = path.match(/^\/read\/cv(\d+)/i);
    if (read) return `https://www.bilibili.com/read/cv${read[1]}`;
    const opus = path.match(/^\/opus\/(\d+)/i);
    if (opus) return `https://www.bilibili.com/opus/${opus[1]}`;
    return `https://www.bilibili.com${path || '/'}`;
  }

  if (!ZHIHU_HOST.test(host)) return cleanGenericUrl(url);
  const answer = path.match(/^\/question\/(\d+)\/answer\/(\d+)$/);
  if (answer) return `https://www.zhihu.com/question/${answer[1]}/answer/${answer[2]}`;

  const article = path.match(/^\/p\/(\d+)$/);
  if (article) return `https://www.zhihu.com/p/${article[1]}`;

  const pin = path.match(/^\/pin\/(\d+)$/);
  if (pin) return `https://www.zhihu.com/pin/${pin[1]}`;

  const question = path.match(/^\/question\/(\d+)$/);
  if (question) return `https://www.zhihu.com/question/${question[1]}`;

  return `https://www.zhihu.com${path || '/'}`;
}

export function detectType(canonicalUrl: string): ItemType {
  let url: URL;
  try {
    url = new URL(canonicalUrl);
  } catch {
    return 'other';
  }
  const host = url.hostname.toLowerCase();
  const path = url.pathname;

  if (host === 't.bilibili.com') return 'dynamic';
  if (BILIBILI_HOST.test(host)) {
    if (/^\/video\//.test(path)) return 'video';
    if (/^\/read\//.test(path)) return 'article';
    if (/^\/opus\//.test(path)) return 'dynamic';
    return 'other';
  }

  if (!ZHIHU_HOST.test(host)) return 'other';
  if (/^\/question\/\d+\/answer\/\d+$/.test(path)) return 'answer';
  if (/^\/p\/\d+$/.test(path)) return 'article';
  if (/^\/pin\/\d+$/.test(path)) return 'pin';
  if (/^\/question\/\d+$/.test(path)) return 'question';
  return 'other';
}

/**
 * RSSHub's activities feed prefixes titles with "<actor> 回答了问题: ".
 * Keep only the real title when the prefix is present.
 */
export function cleanTitle(rawTitle: string | undefined, author: string | undefined): string {
  const text = decodeEntities(stripHtml(rawTitle ?? ''));
  const firstLine = text
    .split('\n')
    .map((line) => line.trim())
    .find((line) => line.length > 0);
  // Pin titles from RSSHub contain the body after a <br>; keep only the first line.
  const base = text.includes('\n') && firstLine && firstLine.length >= 2 ? firstLine : text;
  let title = base.replace(/\s+/g, ' ').trim();
  if (!title) return '无标题';
  if (author) {
    const name = author.trim();
    if (name && title.startsWith(name)) {
      const rest = title.slice(name.length).trimStart();
      const colon = rest.search(/[:：]/);
      if (colon >= 0) {
        const candidate = rest.slice(colon + 1).trim();
        if (candidate.length >= 2) title = candidate;
      }
    }
  }
  if (title.length > 300) title = truncate(title, 300);
  return title;
}

export function contentHash(text: string): string {
  return createHash('sha256').update(text).digest('hex');
}

export function itemId(canonicalUrl: string): string {
  return contentHash(canonicalUrl);
}

export function normalizeFeedItem(input: FeedItemInput, options: NormalizeOptions): NormalizeResult {
  const canonicalUrl = canonicalizeUrl(input.link);
  if (!canonicalUrl) return { ok: false, reason: 'missing-or-invalid-link' };

  const type = detectType(canonicalUrl);
  const fallbackAuthor = options.fallbackAuthor ?? options.sourceName;
  const author =
    (typeof input.creator === 'string' && input.creator.trim()) ||
    (typeof input.author === 'string' && input.author.trim()) ||
    fallbackAuthor;

  const rawContent =
    (typeof input.content === 'string' && input.content) ||
    (typeof input.contentSnippet === 'string' && input.contentSnippet) ||
    (typeof input.summary === 'string' && input.summary) ||
    '';
  const contentText = truncate(stripHtml(rawContent), options.maxContentChars ?? 20_000);
  const title = cleanTitle(input.title || contentText.slice(0, 60), author);

  const seenAt = options.seenAt ?? new Date();
  const dateCandidate = input.isoDate || input.pubDate;
  let published = dateCandidate ? new Date(dateCandidate) : new Date(Number.NaN);
  if (Number.isNaN(published.getTime())) published = seenAt;
  // Guard against feeds reporting dates far in the future.
  if (published.getTime() > seenAt.getTime() + 24 * 60 * 60 * 1000) published = seenAt;

  const item: NormalizedItem = {
    id: itemId(canonicalUrl),
    canonicalUrl,
    url: canonicalUrl,
    type,
    title,
    author: author.trim() || options.sourceName,
    excerpt: truncate(contentText.replace(/\s+/g, ' ').trim(), 200),
    contentText,
    publishedAt: published.toISOString(),
    sourceKey: options.sourceKey,
    sourceName: options.sourceName,
    ...(typeof input.guid === 'string' && input.guid ? { guid: input.guid } : {}),
  };
  return { ok: true, item };
}
