import { z } from 'zod';
import { itemTypeSchema, type ItemType } from './config.js';

export const PLATFORMS = ['zhihu', 'bilibili', 'rss'] as const;
export type Platform = (typeof PLATFORMS)[number];

export const ZHIHU_SOURCES = ['activities', 'answers', 'posts', 'pins'] as const;
export const BILIBILI_SOURCES = ['dynamic', 'video', 'article'] as const;
export type ZhihuSource = (typeof ZHIHU_SOURCES)[number];
export type BilibiliSource = (typeof BILIBILI_SOURCES)[number];
export type SubscriptionSource = ZhihuSource | BilibiliSource | 'rss';


export class SubscriptionValidationError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'SubscriptionValidationError';
  }
}

export interface ResolvedProfile {
  identifier: string;
  inferredSource?: SubscriptionSource;
}

function parseHttpUrl(value: string): URL | null {
  try {
    const url = new URL(value);
    if (url.protocol === 'http:' || url.protocol === 'https:') return url;
  } catch {
    // Not a URL; treated as a raw identifier below.
  }
  return null;
}

export function resolveProfileInput(platform: Platform, raw: string): ResolvedProfile {
  const url = parseHttpUrl(raw);
  if (!url) return { identifier: raw };

  const host = url.hostname.toLowerCase();
  if (platform === 'zhihu') {
    if (/(^|\.)bilibili\.com$/i.test(host)) {
      throw new SubscriptionValidationError('这是 B站 主页链接，请先把平台切换为 B站');
    }
    if (!/(^|\.)zhihu\.com$/i.test(host)) {
      throw new SubscriptionValidationError('知乎主页链接应形如 https://www.zhihu.com/people/<id>');
    }
    const match = url.pathname.match(/^\/people\/([^/]+)(?:\/(.*))?$/);
    if (!match) {
      throw new SubscriptionValidationError('知乎主页链接应形如 https://www.zhihu.com/people/<id>');
    }
    let id: string;
    try {
      id = decodeURIComponent(match[1] ?? '');
    } catch {
      throw new SubscriptionValidationError('知乎主页链接中的 ID 无法识别');
    }
    const section = (match[2] ?? '').split('/')[0];
    const inferredSource =
      section === 'answers'
        ? 'answers'
        : section === 'posts'
          ? 'posts'
          : section === 'pins'
            ? 'pins'
            : undefined;
    return { identifier: id, inferredSource };
  }

  if (platform === 'bilibili') {
    if (/(^|\.)zhihu\.com$/i.test(host)) {
      throw new SubscriptionValidationError('这是知乎主页链接，请先把平台切换为知乎');
    }
    let match = url.pathname.match(/^\/(\d+)(?:\/(.*))?$/);
    if (!match && /(^|\.)bilibili\.com$/i.test(host)) {
      match = url.pathname.match(/^\/space\/(\d+)(?:\/(.*))?$/);
    }
    if (!match || !/(^|\.)(bilibili\.com)$/i.test(host)) {
      throw new SubscriptionValidationError('B站主页链接应形如 https://space.bilibili.com/<uid>');
    }
    const tail = match[2] ?? '';
    const inferredSource = /video/i.test(tail) ? 'video' : /article|read/i.test(tail) ? 'article' : undefined;
    return { identifier: match[1] ?? '', inferredSource };
  }

  return { identifier: raw };
}


export interface Subscription {
  id: string;
  platform: Platform;
  name: string;
  identifier: string;
  channel: string;
  sources: SubscriptionSource[];
  includeTypes: ItemType[];
  enabled: boolean;
  createdAt: string;
  updatedAt: string;
}

export interface SubscriptionInput {
  platform: Platform;
  name: string;
  identifier: string;
  channel: string;
  sources: SubscriptionSource[];
  includeTypes: ItemType[];
  enabled: boolean;
}

export function platformLabel(platform: Platform): string {
  switch (platform) {
    case 'zhihu':
      return '知乎';
    case 'bilibili':
      return 'B站';
    case 'rss':
      return 'RSS';
  }
}

export function defaultSources(platform: Platform): SubscriptionSource[] {
  switch (platform) {
    case 'zhihu':
      return ['activities'];
    case 'bilibili':
      return ['dynamic'];
    case 'rss':
      return ['rss'];
  }
}

export function defaultIncludeTypes(platform: Platform): ItemType[] {
  switch (platform) {
    case 'zhihu':
      return ['answer', 'article', 'pin'];
    case 'bilibili':
      return ['video', 'dynamic', 'article'];
    case 'rss':
      return [];
  }
}

export function allowedSources(platform: Platform): readonly string[] {
  switch (platform) {
    case 'zhihu':
      return ZHIHU_SOURCES;
    case 'bilibili':
      return BILIBILI_SOURCES;
    case 'rss':
      return ['rss'];
  }
}

export function allowedIncludeTypes(platform: Platform): ItemType[] {
  switch (platform) {
    case 'zhihu':
      return ['answer', 'article', 'pin', 'question', 'other'];
    case 'bilibili':
      return ['video', 'dynamic', 'article'];
    case 'rss':
      return ['answer', 'article', 'pin', 'question', 'video', 'dynamic', 'other'];
  }
}

export function feedKeyFor(platform: Platform, identifier: string, source: string): string {
  if (platform === 'rss') return `rss:${identifier}`;
  if (platform === 'zhihu') return `${identifier}:${source}`;
  return `${platform}:${identifier}:${source}`;
}

const createSchema = z.object({
  platform: z.enum(PLATFORMS),
  name: z.string().trim().min(1).max(80),
  identifier: z.string().trim().min(1).max(500),
  channel: z.string().trim().max(40).optional(),
  sources: z.array(z.string().trim().min(1)).min(1).max(4).optional(),
  includeTypes: z.array(itemTypeSchema).max(10).optional(),
  enabled: z.boolean().default(true),
});

function validateUrl(value: string): boolean {
  try {
    const url = new URL(value);
    return url.protocol === 'http:' || url.protocol === 'https:';
  } catch {
    return false;
  }
}

export function normalizeSubscriptionInput(raw: unknown): SubscriptionInput {
  const parsed = createSchema.parse(raw);
  const { platform } = parsed;
  const allowed = new Set<string>(allowedSources(platform));

  if (platform === 'rss' && !validateUrl(parsed.identifier)) {
    throw new SubscriptionValidationError('RSS 地址必须是完整的 http(s) URL');
  }

  const resolved = resolveProfileInput(platform, parsed.identifier);
  if (platform === 'zhihu' && !/^[A-Za-z0-9_-]+$/.test(resolved.identifier)) {
    throw new SubscriptionValidationError('知乎 ID 只能包含字母、数字、下划线和短横线');
  }
  if (platform === 'bilibili' && !/^\d+$/.test(resolved.identifier)) {
    throw new SubscriptionValidationError('B站 UID 必须是数字');
  }
  const fallbackSources =
    resolved.inferredSource !== undefined ? [resolved.inferredSource] : defaultSources(platform);
  const sources = [...new Set(parsed.sources ?? fallbackSources)];
  for (const source of sources) {
    if (!allowed.has(source)) {
      throw new SubscriptionValidationError(`${platformLabel(platform)} 不支持来源 ${source}`);
    }
  }

  const allowedTypes = new Set<string>(allowedIncludeTypes(platform));
  const includeTypes = parsed.includeTypes ?? defaultIncludeTypes(platform);
  for (const type of includeTypes) {
    if (!allowedTypes.has(type)) {
      throw new SubscriptionValidationError(`${platformLabel(platform)} 不支持内容类型 ${type}`);
    }
  }

  return {
    platform,
    name: parsed.name,
    identifier: resolved.identifier,
    channel: parsed.channel && parsed.channel.length > 0 ? parsed.channel : '未分类',
    sources: sources as SubscriptionSource[],
    includeTypes,
    enabled: parsed.enabled,
  };
}
