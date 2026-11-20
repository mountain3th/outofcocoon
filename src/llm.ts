import type { LlmSettings } from './config.js';
import { logger as defaultLogger, type Logger } from './logger.js';
import { withRetry } from './retry.js';
import { truncate } from './html.js';

export interface LlmItem {
  id: string;
  author: string;
  type: string;
  title: string;
  publishedAt: string;
  text: string;
}

export interface LlmResult {
  summary: string | null;
  error: string | null;
}

export interface SummarizeOptions {
  fetchImpl?: typeof fetch;
  timeoutMs?: number;
  attempts?: number;
  log?: Logger;
  maxTextChars?: number;
}

const SYSTEM_PROMPT = `你是我的私人信息助理，负责把当天关注的知乎作者更新浓缩成一段中文导读。
要求：
1. 只依据用户提供的材料，不补充材料之外的事实，不编造数字、引语或结论。
2. 用 150-250 字中文写成 1-2 段，指出共同主题、值得注意的观点或变化；内容很少时简短总结即可。
3. 不做价值判断式的推荐，不重复每条标题。
4. 只输出严格 JSON：{"summary":"..."}，不要 markdown 代码块，不要额外解释。`;

export function buildUserPrompt(items: LlmItem[], maxTextChars = 800, now = new Date()): string {
  const compact = items.map((item) => ({
    id: item.id,
    author: item.author,
    type: item.type,
    title: item.title,
    published_at: item.publishedAt,
    text: truncate(item.text, maxTextChars),
  }));
  return [
    `日期：${now.toISOString().slice(0, 10)}`,
    `今天共有 ${items.length} 条新增内容，JSON 如下：`,
    JSON.stringify(compact),
    '请生成今日综述。',
  ].join('\n\n');
}

export function extractJsonObject(text: string): Record<string, unknown> | null {
  const cleaned = text
    .trim()
    .replace(/^```(?:json)?\s*/i, '')
    .replace(/\s*```$/, '')
    .trim();
  const start = cleaned.indexOf('{');
  if (start === -1) return null;
  let depth = 0;
  let inString = false;
  let escaped = false;
  for (let i = start; i < cleaned.length; i++) {
    const char = cleaned[i];
    if (inString) {
      if (escaped) escaped = false;
      else if (char === '\\') escaped = true;
      else if (char === '"') inString = false;
      continue;
    }
    if (char === '"') inString = true;
    else if (char === '{') depth++;
    else if (char === '}') {
      depth--;
      if (depth === 0) {
        try {
          return JSON.parse(cleaned.slice(start, i + 1)) as Record<string, unknown>;
        } catch {
          return null;
        }
      }
    }
  }
  return null;
}

function parseSummary(content: string): string | null {
  const parsed = extractJsonObject(content);
  if (parsed && typeof parsed.summary === 'string') {
    const summary = parsed.summary.trim();
    if (summary.length >= 10) return truncate(summary, 2000);
  }
  // Some OpenAI-compatible providers ignore the JSON instruction and return prose.
  const prose = content
    .trim()
    .replace(/^```(?:json|markdown|text)?\s*/i, '')
    .replace(/\s*```$/, '')
    .trim();
  if (!prose.startsWith('{') && prose.length >= 20 && prose.length <= 2000) return prose;
  return null;
}

function messageContent(payload: unknown): string {
  const choices = (payload as { choices?: Array<{ message?: { content?: unknown } }> }).choices;
  const content = choices?.[0]?.message?.content;
  if (typeof content === 'string') return content;
  if (Array.isArray(content)) {
    return content
      .map((part) => (part && typeof part === 'object' && 'text' in part ? String((part as { text: unknown }).text) : ''))
      .join('');
  }
  return '';
}

export async function summarizeItems(
  items: LlmItem[],
  settings: LlmSettings,
  options: SummarizeOptions = {},
): Promise<LlmResult> {
  if (items.length === 0) return { summary: null, error: 'no items' };
  if (!settings.apiKey) return { summary: null, error: 'LLM_API_KEY is not configured' };

  const log = options.log ?? defaultLogger;
  const fetchImpl = options.fetchImpl ?? fetch;
  const maxTextChars = options.maxTextChars ?? 800;

  const body = {
    model: settings.model,
    messages: [
      { role: 'system', content: SYSTEM_PROMPT },
      { role: 'user', content: buildUserPrompt(items, maxTextChars) },
    ],
    temperature: 0.3,
    max_tokens: 1200,
    stream: false,
  };

  try {
    const text = await withRetry(
      async () => {
        const response = await fetchImpl(`${settings.baseUrl}/chat/completions`, {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            Authorization: `Bearer ${settings.apiKey}`,
            'User-Agent': 'ReadHub/0.1',
          },
          body: JSON.stringify(body),
          signal: AbortSignal.timeout(options.timeoutMs ?? 90_000),
        });
        const raw = await response.text();
        if (!response.ok) {
          throw new LlmHttpError(response.status, raw.slice(0, 400));
        }
        return raw;
      },
      {
        attempts: options.attempts ?? 2,
        delaysMs: [2000],
        shouldRetry: (error) =>
          !(error instanceof LlmHttpError) || error.status === 429 || error.status >= 500,
        label: 'llm summary',
        log,
      },
    );

    let payload: unknown;
    try {
      payload = JSON.parse(text);
    } catch {
      return { summary: null, error: `LLM returned non-JSON HTTP body (${text.slice(0, 120)})` };
    }
    const content = messageContent(payload);
    if (!content) return { summary: null, error: 'LLM response has no message content' };
    const summary = parseSummary(content);
    if (!summary) return { summary: null, error: `LLM summary was empty or malformed (${content.slice(0, 120)})` };
    return { summary, error: null };
  } catch (error) {
    const message = error instanceof LlmHttpError ? `LLM HTTP ${error.status}: ${error.bodySnippet}` : (error as Error).message;
    log.warn('llm summary failed; falling back to plain digest', { error: message });
    return { summary: null, error: message };
  }
}

class LlmHttpError extends Error {
  constructor(
    readonly status: number,
    readonly bodySnippet: string,
  ) {
    super(`LLM HTTP ${status}`);
    this.name = 'LlmHttpError';
  }
}
