import { join } from 'node:path';
import { loadAppConfig, loadDotEnv, parseEnv } from './config.js';
import { openDatabase } from './db.js';
import { createLogger } from './logger.js';
import { createMailer } from './mailer.js';
import { ReadHubService } from './service.js';
import { Store } from './store.js';

const HELP = `ReadHub CLI

Usage:
  readhub ingest                 Fetch all feeds once
  readhub digest [--dry-run]     Build/send today's digest (--dry-run writes HTML preview)
                 [--no-llm]      Skip the LLM summary for this run
  readhub check                  Check RSSHub, feed, cookie, SMTP and LLM configuration
  readhub test-email             Send a test email with sample items

Environment:
  Reads .env in the current directory (Docker supplies env_file instead).
`;

function formatCheck(level: 'ok' | 'warn' | 'error', name: string, detail: string): string {
  const tag = level === 'ok' ? '[ok]  ' : level === 'warn' ? '[warn]' : '[fail]';
  return `${tag} ${name.padEnd(13)} ${detail}`;
}

async function main(): Promise<void> {
  const command = process.argv[2];
  if (!command || command === '--help' || command === '-h' || command === 'help') {
    process.stdout.write(HELP);
    return;
  }

  loadDotEnv();
  const env = parseEnv();
  const log = createLogger(env.logLevel, { service: 'readhub', command });
  const config = loadAppConfig(env.configPath);
  const store = new Store(openDatabase(join(env.dataDir, 'readhub.db')));

  let mailer;
  try {
    mailer = createMailer(env, log);
  } catch (error) {
    log.debug('SMTP not configured', { error });
  }

  const service = new ReadHubService({ env, config, store, mailer, log });

  try {
    switch (command) {
      case 'ingest': {
        const summary = await service.ingest('cli');
        process.stdout.write(JSON.stringify(summary, null, 2) + '\n');
        if (summary.failed > 0 && summary.ok === 0) process.exitCode = 1;
        break;
      }
      case 'digest': {
        const dryRun = process.argv.includes('--dry-run');
        const noLlm = process.argv.includes('--no-llm');
        const outcome = await service.runDigest({ dryRun, noLlm, trigger: 'cli' });
        process.stdout.write(JSON.stringify(outcome, null, 2) + '\n');
        if (outcome.status === 'failed') process.exitCode = 1;
        break;
      }
      case 'check': {
        const report = await service.check();
        for (const check of report.checks) {
          process.stdout.write(formatCheck(check.level, check.name, check.detail) + '\n');
        }
        process.stdout.write(report.ok ? '\nAll required checks passed.\n' : '\nSome required checks failed.\n');
        if (!report.ok) process.exitCode = 1;
        break;
      }
      case 'test-email': {
        const messageId = await service.sendTestEmail();
        process.stdout.write(`test email sent: ${messageId}\n`);
        break;
      }
      default:
        process.stderr.write(`unknown command: ${command}\n\n${HELP}`);
        process.exitCode = 1;
    }
  } finally {
    store.close();
  }
}

main().catch((error: unknown) => {
  process.stderr.write(`readhub ${process.argv[2] ?? ''} failed: ${(error as Error).message}\n`);
  process.exit(1);
});
