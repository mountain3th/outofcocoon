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

export interface Subscription {
  id: string;
  platform: Platform;
  name: string;
  identifier: string;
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

  if (platform === 'zhihu' && !/^[A-Za-z0-9_-]+$/.test(parsed.identifier)) {
    throw new SubscriptionValidationError('知乎 ID 只能包含字母、数字、下划线和短横线');
  }
  if (platform === 'bilibili' && !/^\d+$/.test(parsed.identifier)) {
    throw new SubscriptionValidationError('B站 UID 必须是数字');
  }
  if (platform === 'rss' && !validateUrl(parsed.identifier)) {
    throw new SubscriptionValidationError('RSS 地址必须是完整的 http(s) URL');
  }

  const sources = [...new Set(parsed.sources ?? defaultSources(platform))];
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
    identifier: parsed.identifier,
    sources: sources as SubscriptionSource[],
    includeTypes,
    enabled: parsed.enabled,
  };
}
