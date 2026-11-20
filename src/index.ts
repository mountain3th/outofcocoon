import { join } from 'node:path';
import { loadAppConfig, loadDotEnv, parseEnv } from './config.js';
import { openDatabase } from './db.js';
import { createLogger } from './logger.js';
import { createMailer } from './mailer.js';
import { Scheduler } from './scheduler.js';
import { ReadHubService } from './service.js';
import { startHttpServer } from './server.js';
import { Store } from './store.js';

async function main(): Promise<void> {
  loadDotEnv();
  const env = parseEnv();
  const log = createLogger(env.logLevel, { service: 'readhub' });
  const config = loadAppConfig(env.configPath);

  const store = new Store(openDatabase(join(env.dataDir, 'readhub.db')));
  const stale = store.cleanupStaleRuns();
  if (stale > 0) log.warn('marked stale digest runs as failed', { count: stale });

  let mailer;
  try {
    mailer = createMailer(env, log);
  } catch (error) {
    log.warn('SMTP not ready; digest will fail until .env is filled', { error });
  }

  const service = new ReadHubService({ env, config, store, mailer, log });
  const server = await startHttpServer(service, env, log);
  const scheduler = new Scheduler(service, config, log);
  scheduler.start();

  log.info('readhub starting', {
    authors: config.authors.map((author) => author.zhihuId),
    feeds: config.extraFeeds.length,
    config: env.configPath,
    dataDir: env.dataDir,
    llm: Boolean(env.llm.apiKey),
    mail: Boolean(mailer),
  });

  void scheduler.bootstrap();

  let shuttingDown = false;
  const shutdown = (signal: string) => {
    if (shuttingDown) return;
    shuttingDown = true;
    log.info('shutting down', { signal });
    scheduler.stop();
    const force = setTimeout(() => {
      log.error('graceful shutdown timed out');
      process.exit(1);
    }, 10_000);
    force.unref();
    server.close(() => {
      try {
        store.close();
      } catch (error) {
        log.error('failed to close database', { error });
      }
      clearTimeout(force);
      process.exit(0);
    });
  };

  process.on('SIGTERM', () => shutdown('SIGTERM'));
  process.on('SIGINT', () => shutdown('SIGINT'));
  process.on('unhandledRejection', (error) => {
    log.error('unhandled rejection', { error });
  });
  process.on('uncaughtException', (error) => {
    log.error('uncaught exception', { error });
  });
}

main().catch((error: unknown) => {
  const message = error instanceof Error ? error.stack ?? error.message : String(error);
  process.stderr.write(`readhub failed to start: ${message}\n`);
  process.exit(1);
});
