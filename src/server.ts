import { timingSafeEqual } from 'node:crypto';
import { createServer, type IncomingMessage, type Server, type ServerResponse } from 'node:http';
import type { Env } from './config.js';
import { logger as defaultLogger, type Logger } from './logger.js';
import { ZodError } from 'zod';
import { SubscriptionValidationError } from './subscriptions.js';
import type { ReadHubService } from './service.js';
import type { StoredItem } from './store.js';

// The Flutter client can run as a web app, so every response carries permissive CORS
// headers. Reads still require the bearer token; no cookies or credentials are used.
const CORS_HEADERS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, POST, PATCH, DELETE, OPTIONS',
  'Access-Control-Allow-Headers': 'Authorization, Content-Type',
  'Access-Control-Max-Age': '86400',
};

function sendJson(res: ServerResponse, status: number, payload: unknown): void {
  const body = JSON.stringify(payload);
  res.writeHead(status, {
    ...CORS_HEADERS,
    'Content-Type': 'application/json; charset=utf-8',
    'Cache-Control': 'no-store',
    'X-Content-Type-Options': 'nosniff',
    'Content-Length': Buffer.byteLength(body),
  });
  res.end(body);
}

function toApiItem(item: StoredItem): Record<string, unknown> {
  return {
    id: item.id,
    title: item.title,
    url: item.url,
    type: item.type,
    author: item.author,
    source: item.sourceName,
    excerpt: item.excerpt,
    published_at: item.publishedAt,
    first_seen_at: item.firstSeenAt,
    sent_at: item.sentAt,
  };
}

function parseLimit(url: URL): number {
  const rawLimit = Number(url.searchParams.get('limit') ?? '50');
  return Number.isFinite(rawLimit) ? Math.min(200, Math.max(1, Math.floor(rawLimit))) : 50;
}

class BadRequestError extends Error {
  constructor(message: string, readonly status = 400) {
    super(message);
    this.name = 'BadRequestError';
  }
}

async function readJsonBody(req: IncomingMessage): Promise<unknown> {
  const chunks: Buffer[] = [];
  let size = 0;
  for await (const chunk of req) {
    const buffer = Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk);
    size += buffer.length;
    if (size > 64 * 1024) throw new BadRequestError('request body is too large', 413);
    chunks.push(buffer);
  }
  if (chunks.length === 0) return {};
  try {
    return JSON.parse(Buffer.concat(chunks).toString('utf8'));
  } catch {
    throw new BadRequestError('request body must be valid JSON');
  }
}

function bearerMatches(req: IncomingMessage, token: string): boolean {
  const header = req.headers.authorization;
  if (!header || !header.startsWith('Bearer ')) return false;
  const provided = Buffer.from(header.slice('Bearer '.length));
  const expected = Buffer.from(token);
  return provided.length === expected.length && timingSafeEqual(provided, expected);
}

export function createHttpServer(service: ReadHubService, env: Env, log: Logger = defaultLogger): Server {
  return createServer(async (req, res) => {
    const started = Date.now();
    const method = req.method ?? 'GET';
    let url: URL;
    try {
      url = new URL(req.url ?? '/', 'http://localhost');
    } catch {
      sendJson(res, 400, { error: 'bad request' });
      return;
    }

    res.on('finish', () => {
      log.debug('http request', { method, path: url.pathname, status: res.statusCode, ms: Date.now() - started });
    });

    try {
      if (method === 'OPTIONS') {
        res.writeHead(204, { ...CORS_HEADERS, 'Content-Length': '0' });
        res.end();
        return;
      }

      if (url.pathname === '/healthz' && method === 'GET') {
        const status = service.status();
        sendJson(res, 200, {
          status: 'ok',
          now: new Date().toISOString(),
          uptime_s: Math.round(process.uptime()),
          ...status,
        });
        return;
      }

      if (!url.pathname.startsWith('/api/')) {
        sendJson(res, 404, { error: 'not found' });
        return;
      }

      if (!env.apiToken) {
        sendJson(res, 503, { error: 'API_TOKEN is not configured' });
        return;
      }
      if (!bearerMatches(req, env.apiToken)) {
        sendJson(res, 401, { error: 'unauthorized' });
        return;
      }

      if (url.pathname === '/api/v1/digests/latest' && method === 'GET') {
        const digest = service.latestDigestForApi();
        if (!digest) {
          sendJson(res, 404, { error: 'no digest sent yet' });
          return;
        }
        sendJson(res, 200, digest);
        return;
      }

      if (url.pathname === '/api/v1/digests/run' && method === 'POST') {
        const status = service.status();
        if (status.digestRunning) {
          sendJson(res, 409, { error: 'digest already running' });
          return;
        }
        if (!status.mailConfigured) {
          sendJson(res, 503, { error: 'SMTP is not configured' });
          return;
        }
        void service.runDigest({ trigger: 'api' }).catch((error: unknown) => {
          log.error('api-triggered digest failed', { error });
        });
        sendJson(res, 202, { status: 'started' });
        return;
      }

      if (url.pathname === '/api/v1/overview' && method === 'GET') {
        const status = service.status();
        sendJson(res, 200, {
          generated_at: new Date().toISOString(),
          status,
          digest: service.latestDigestForApi(),
          items: service.listItems(null, parseLimit(url)).map(toApiItem),
        });
        return;
      }

      if (url.pathname === '/api/v1/items' && method === 'GET') {
        const query = url.searchParams.get('q')?.trim() ?? '';
        if (query.length > 100) {
          sendJson(res, 400, { error: 'q must be 100 characters or fewer' });
          return;
        }
        const since = url.searchParams.get('since');
        if (since && Number.isNaN(new Date(since).getTime())) {
          sendJson(res, 400, { error: 'since must be an ISO date' });
          return;
        }
        const items = (query
          ? service.searchItems(query, parseLimit(url))
          : service.listItems(since, parseLimit(url))
        ).map(toApiItem);
        sendJson(res, 200, { items, ...(query ? { query } : {}) });
        return;
      }

      if (url.pathname === '/api/v1/subscriptions' && method === 'GET') {
        sendJson(res, 200, { subscriptions: service.listSubscriptions() });
        return;
      }

      if (url.pathname === '/api/v1/subscriptions' && method === 'POST') {
        const subscription = service.addSubscription(await readJsonBody(req));
        const refresh =
          url.searchParams.get('refresh') === '1' ? await service.refreshSubscription(subscription.id) : null;
        sendJson(res, 201, { subscription, ...(refresh ? { refresh } : {}) });
        return;
      }

      const subscriptionRefreshMatch = url.pathname.match(/^\/api\/v1\/subscriptions\/([^/]+)\/refresh$/);
      if (subscriptionRefreshMatch && method === 'POST') {
        const summary = await service.refreshSubscription(
          decodeURIComponent(subscriptionRefreshMatch[1] ?? ''),
        );
        if (!summary) {
          sendJson(res, 404, { error: 'subscription not found' });
          return;
        }
        sendJson(res, 200, { summary });
        return;
      }

      const subscriptionMatch = url.pathname.match(/^\/api\/v1\/subscriptions\/([^/]+)$/);
      if (subscriptionMatch && method === 'PATCH') {
        const body = await readJsonBody(req);
        if (!body || typeof body !== 'object' || typeof (body as { enabled?: unknown }).enabled !== 'boolean') {
          throw new BadRequestError('enabled must be a boolean');
        }
        const subscription = service.setSubscriptionEnabled(
          decodeURIComponent(subscriptionMatch[1] ?? ''),
          (body as { enabled: boolean }).enabled,
        );
        if (!subscription) {
          sendJson(res, 404, { error: 'subscription not found' });
          return;
        }
        sendJson(res, 200, { subscription });
        return;
      }

      if (subscriptionMatch && method === 'DELETE') {
        const removed = service.removeSubscription(decodeURIComponent(subscriptionMatch[1] ?? ''));
        if (!removed) {
          sendJson(res, 404, { error: 'subscription not found' });
          return;
        }
        sendJson(res, 200, { deleted: true });
        return;
      }

      if (
        url.pathname.startsWith('/api/v1/digests') ||
        url.pathname.startsWith('/api/v1/items') ||
        url.pathname.startsWith('/api/v1/overview') ||
        url.pathname.startsWith('/api/v1/subscriptions')
      ) {
        sendJson(res, 405, { error: 'method not allowed' });
        return;
      }

      sendJson(res, 404, { error: 'not found' });
    } catch (error) {
      if (error instanceof BadRequestError) {
        sendJson(res, error.status, { error: error.message });
        return;
      }
      if (error instanceof ZodError) {
        const message = error.issues[0]?.message ?? 'invalid request';
        sendJson(res, 400, { error: message });
        return;
      }
      if (error instanceof SubscriptionValidationError) {
        sendJson(res, 400, { error: error.message });
        return;
      }
      const message = (error as Error).message;
      if (message.includes('UNIQUE constraint failed')) {
        sendJson(res, 409, { error: '订阅已存在' });
        return;
      }
      log.error('http handler failed', { path: url.pathname, error });
      if (!res.headersSent) sendJson(res, 500, { error: 'internal error' });
    }
  });
}

export function startHttpServer(service: ReadHubService, env: Env, log: Logger = defaultLogger): Promise<Server> {
  const server = createHttpServer(service, env, log);
  return new Promise((resolve, reject) => {
    server.once('error', reject);
    server.listen(env.port, env.host, () => {
      log.info('http server listening', { host: env.host, port: env.port });
      resolve(server);
    });
  });
}
