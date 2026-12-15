import { existsSync, readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { Cron } from 'croner';
import { parse as parseYaml } from 'yaml';
import { z } from 'zod';
import type { LogLevel } from './logger.js';

export class ConfigError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'ConfigError';
  }
}

export type SourceKind = 'activities' | 'answers' | 'posts' | 'pins';
export type ItemType = 'answer' | 'article' | 'pin' | 'question' | 'video' | 'dynamic' | 'other';

export interface AuthorConfig {
  name: string;
  zhihuId: string;
  sources: SourceKind[];
  includeTypes: ItemType[];
  enabled: boolean;
}

export interface ExtraFeed {
  name: string;
  url: string;
}

export interface AppConfig {
  timezone: string;
  ingestCron: string;
  digestCron: string;
  digestRetryCron: string;
  initialLookbackHours: number;
  sendWhenEmpty: boolean;
  maxItemsPerDigest: number;
  llmMaxItems: number;
  authors: AuthorConfig[];
  extraFeeds: ExtraFeed[];
}

export interface SmtpSettings {
  host: string;
  port: number;
  secure: boolean;
  user?: string;
  pass?: string;
  from?: string;
  to?: string;
}

export interface LlmSettings {
  baseUrl: string;
  model: string;
  apiKey?: string;
}

export interface Env {
  smtp: SmtpSettings;
  llm: LlmSettings;
  apiToken?: string;
  rsshubBaseUrl: string;
  port: number;
  host: string;
  logLevel: LogLevel;
  timezone: string;
  dataDir: string;
  configPath: string;
}

const emptyToUndefined = (value: unknown): unknown => {
  if (typeof value === 'string' && value.trim() === '') return undefined;
  return value;
};

const optionalString = z.preprocess(emptyToUndefined, z.string().min(1).optional());

const envSchema = z.object({
  SMTP_HOST: z.preprocess(emptyToUndefined, z.string().min(1).default('smtp.163.com')),
  SMTP_PORT: z.preprocess(emptyToUndefined, z.coerce.number().int().min(1).max(65535).default(465)),
  SMTP_SECURE: z.preprocess(emptyToUndefined, z.string().default('true')),
  SMTP_USER: optionalString,
  SMTP_PASS: optionalString,
  MAIL_FROM: optionalString,
  MAIL_TO: optionalString,
  LLM_BASE_URL: z.preprocess(
    emptyToUndefined,
    z
      .string()
      .default('https://opencode.ai/inference/openai/v1')
      .refine((value) => {
        try {
          new URL(value);
          return true;
        } catch {
          return false;
        }
      }, 'LLM_BASE_URL must be a valid URL'),
  ),
  LLM_MODEL: z.preprocess(emptyToUndefined, z.string().min(1).default('deepseek-v4.1-flash')),
  LLM_API_KEY: optionalString,
  API_TOKEN: optionalString,
  RSSHUB_BASE_URL: z.preprocess(
    emptyToUndefined,
    z
      .string()
      .default('http://rsshub:1200')
      .refine((value) => {
        try {
          new URL(value);
          return true;
        } catch {
          return false;
        }
      }, 'RSSHUB_BASE_URL must be a valid URL'),
  ),
  PORT: z.preprocess(emptyToUndefined, z.coerce.number().int().min(1).max(65535).default(8787)),
  HOST: z.preprocess(emptyToUndefined, z.string().default('0.0.0.0')),
  LOG_LEVEL: z.preprocess(emptyToUndefined, z.enum(['debug', 'info', 'warn', 'error']).default('info')),
  TZ: z.preprocess(emptyToUndefined, z.string().default('Asia/Shanghai')),
  DATA_DIR: z.preprocess(emptyToUndefined, z.string().default('./data')),
  READHUB_CONFIG: z.preprocess(emptyToUndefined, z.string().default('config/feeds.yaml')),
});

export function loadDotEnv(path = '.env'): void {
  if (!existsSync(path)) return;
  try {
    process.loadEnvFile(path);
  } catch (error) {
    throw new ConfigError(`failed to load ${path}: ${(error as Error).message}`);
  }
}

export function parseEnv(source: NodeJS.ProcessEnv = process.env): Env {
  const parsed = envSchema.safeParse(source);
  if (!parsed.success) {
    const details = parsed.error.issues.map((issue) => `${issue.path.join('.')}: ${issue.message}`).join('; ');
    throw new ConfigError(`invalid environment: ${details}`);
  }
  const value = parsed.data;
  const secureRaw = String(value.SMTP_SECURE).toLowerCase();
  if (!['true', 'false', '1', '0', 'yes', 'no'].includes(secureRaw)) {
    throw new ConfigError('SMTP_SECURE must be true or false');
  }
  return {
    smtp: {
      host: value.SMTP_HOST,
      port: value.SMTP_PORT,
      secure: ['true', '1', 'yes'].includes(secureRaw),
      user: value.SMTP_USER,
      pass: value.SMTP_PASS,
      from: value.MAIL_FROM,
      to: value.MAIL_TO ?? value.MAIL_FROM,
    },
    llm: {
      baseUrl: value.LLM_BASE_URL.replace(/\/+$/, ''),
      model: value.LLM_MODEL,
      apiKey: value.LLM_API_KEY,
    },
    apiToken: value.API_TOKEN,
    rsshubBaseUrl: value.RSSHUB_BASE_URL.replace(/\/+$/, ''),
    port: value.PORT,
    host: value.HOST,
    logLevel: value.LOG_LEVEL,
    timezone: value.TZ,
    dataDir: resolve(value.DATA_DIR),
    configPath: resolve(value.READHUB_CONFIG),
  };
}

const sourceSchema = z.enum(['activities', 'answers', 'posts', 'pins']);
export const itemTypeSchema = z.enum(['answer', 'article', 'pin', 'question', 'video', 'dynamic', 'other']);

const authorSchema = z.object({
  name: z.string().min(1, 'author.name is required'),
  zhihuId: z
    .string()
    .min(1, 'author.zhihuId is required')
    .regex(/^[A-Za-z0-9_-]+$/, 'author.zhihuId may only contain letters, digits, _ and -'),
  sources: z.array(sourceSchema).min(1).default(['activities']),
  includeTypes: z.array(itemTypeSchema).min(1).default(['answer', 'article', 'pin']),
  enabled: z.boolean().default(true),
});

const extraFeedSchema = z.object({
  name: z.string().min(1),
  url: z.string().refine((value) => {
    try {
      const url = new URL(value);
      return url.protocol === 'http:' || url.protocol === 'https:';
    } catch {
      return false;
    }
  }, 'extraFeeds.url must be http(s)'),
});

const configSchema = z.object({
  timezone: z.string().default('Asia/Shanghai'),
  ingestCron: z.string().default('0 * * * *'),
  digestCron: z.string().default('0 19 * * *'),
  digestRetryCron: z.string().default('0 21 * * *'),
  initialLookbackHours: z.number().int().min(0).max(24 * 30).default(24),
  sendWhenEmpty: z.boolean().default(false),
  maxItemsPerDigest: z.number().int().min(1).max(200).default(30),
  llmMaxItems: z.number().int().min(1).max(100).default(30),
  authors: z.array(authorSchema).min(1, 'at least one author is required'),
  extraFeeds: z.array(extraFeedSchema).default([]),
});

function assertTimezone(timezone: string): void {
  try {
    new Intl.DateTimeFormat('en-US', { timeZone: timezone }).format(new Date());
  } catch {
    throw new ConfigError(`invalid timezone: ${timezone}`);
  }
}

function assertCron(expression: string, timezone: string, field: string): void {
  if (!expression.trim()) return;
  try {
    new Cron(expression, { paused: true, timezone });
  } catch (error) {
    throw new ConfigError(`invalid ${field} "${expression}": ${(error as Error).message}`);
  }
}

export function parseAppConfig(raw: unknown): AppConfig {
  const parsed = configSchema.safeParse(raw);
  if (!parsed.success) {
    const details = parsed.error.issues.map((issue) => `${issue.path.join('.')}: ${issue.message}`).join('; ');
    throw new ConfigError(`invalid config: ${details}`);
  }
  const config = parsed.data;
  assertTimezone(config.timezone);
  assertCron(config.ingestCron, config.timezone, 'ingestCron');
  assertCron(config.digestCron, config.timezone, 'digestCron');
  assertCron(config.digestRetryCron, config.timezone, 'digestRetryCron');

  const activeAuthors = config.authors.filter((author) => author.enabled);
  if (activeAuthors.length === 0 && config.extraFeeds.length === 0) {
    throw new ConfigError('no enabled authors or extraFeeds configured');
  }
  return config;
}

export function loadAppConfig(path: string): AppConfig {
  if (!existsSync(path)) {
    throw new ConfigError(`config file not found: ${path}`);
  }
  let raw: unknown;
  try {
    raw = parseYaml(readFileSync(path, 'utf8'));
  } catch (error) {
    throw new ConfigError(`failed to parse ${path}: ${(error as Error).message}`);
  }
  return parseAppConfig(raw);
}

export function mailConfigured(env: Env): boolean {
  return Boolean(env.smtp.user && env.smtp.pass && env.smtp.from);
}

export function llmConfigured(env: Env): boolean {
  return Boolean(env.llm.apiKey);
}
