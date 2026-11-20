import { Cron } from 'croner';
import type { AppConfig } from './config.js';
import { logger as defaultLogger, type Logger } from './logger.js';
import type { ReadHubService } from './service.js';

export class Scheduler {
  private readonly jobs: Cron[] = [];
  private readonly log: Logger;

  constructor(
    private readonly service: ReadHubService,
    private readonly config: AppConfig,
    log: Logger = defaultLogger,
  ) {
    this.log = log;
  }

  start(): void {
    if (this.config.ingestCron.trim()) {
      this.jobs.push(
        new Cron(
          this.config.ingestCron,
          { timezone: this.config.timezone, protect: true, name: 'readhub-ingest' },
          () => {
            void this.service.ingest('cron').catch((error: unknown) => {
              this.log.error('scheduled ingest failed', { error });
            });
          },
        ),
      );
    }
    if (this.config.digestCron.trim()) {
      this.jobs.push(
        new Cron(
          this.config.digestCron,
          { timezone: this.config.timezone, protect: true, name: 'readhub-digest' },
          () => {
            void this.service.runDigest({ trigger: 'cron' }).catch((error: unknown) => {
              this.log.error('scheduled digest failed', { error });
            });
          },
        ),
      );
    }
    if (this.config.digestRetryCron.trim()) {
      this.log.info('scheduler started', {
        timezone: this.config.timezone,
        ingestCron: this.config.ingestCron,
        digestCron: this.config.digestCron,
        digestRetryCron: this.config.digestRetryCron,
      });
      this.jobs.push(
        new Cron(
          this.config.digestRetryCron,
          { timezone: this.config.timezone, protect: true, name: 'readhub-digest-retry' },
          () => {
            if (!this.service.retryNeeded()) return;
            void this.service.runDigest({ trigger: 'retry' }).catch((error: unknown) => {
              this.log.error('scheduled digest retry failed', { error });
            });
          },
        ),
      );
    }
  }

  /** Run once at startup: collect new items, then catch up a missed digest. */
  async bootstrap(): Promise<void> {
    try {
      await this.service.ingest('startup');
    } catch (error) {
      this.log.error('startup ingest failed', { error });
    }
    await this.catchUpIfNeeded();
  }

  private async catchUpIfNeeded(): Promise<void> {
    if (!this.config.digestCron.trim()) return;
    try {
      const now = new Date();
      const cron = new Cron(this.config.digestCron, {
        timezone: this.config.timezone,
        paused: true,
      });
      const previous = cron.previousRuns(1, now)[0];
      if (!previous) return;
      const sinceMs = now.getTime() - previous.getTime();
      if (sinceMs > 12 * 3600_000) return;

      const lastSuccess = this.service.status().lastDigestAt;
      if (lastSuccess && new Date(lastSuccess).getTime() >= previous.getTime()) return;
      if (this.service.status().digestRunning) return;

      this.log.info('catch-up digest due', {
        scheduledAt: previous.toISOString(),
        lastSuccess,
      });
      await this.service.runDigest({ trigger: 'catch-up' });
    } catch (error) {
      this.log.error('catch-up check failed', { error });
    }
  }

  stop(): void {
    for (const job of this.jobs) job.stop();
    this.jobs.length = 0;
    this.log.info('scheduler stopped');
  }
}
