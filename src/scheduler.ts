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
    this.log.info('scheduler started', {
      timezone: this.config.timezone,
      ingestCron: this.config.ingestCron,
    });
  }

  /** Run once at startup: collect new items. */
  async bootstrap(): Promise<void> {
    try {
      await this.service.ingest('startup');
    } catch (error) {
      this.log.error('startup ingest failed', { error });
    }
  }

  stop(): void {
    for (const job of this.jobs) job.stop();
    this.jobs.length = 0;
    this.log.info('scheduler stopped');
  }
}
