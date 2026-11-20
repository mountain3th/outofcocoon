import { logger, type Logger } from './logger.js';

export interface RetryOptions {
  attempts?: number;
  /** Delay before each retry; length may be shorter than attempts-1. */
  delaysMs?: number[];
  shouldRetry?: (error: unknown) => boolean;
  label?: string;
  log?: Logger;
}

const sleep = (ms: number) => new Promise<void>((resolve) => setTimeout(resolve, ms));

export async function withRetry<T>(fn: () => Promise<T>, options: RetryOptions = {}): Promise<T> {
  const attempts = Math.max(1, options.attempts ?? 3);
  const delays = options.delaysMs ?? [1000, 5000];
  const label = options.label ?? 'operation';
  const log = options.log ?? logger;

  let lastError: unknown;
  for (let attempt = 1; attempt <= attempts; attempt++) {
    try {
      return await fn();
    } catch (error) {
      lastError = error;
      const retryable = options.shouldRetry ? options.shouldRetry(error) : true;
      if (attempt >= attempts || !retryable) break;
      const delay = delays[Math.min(attempt - 1, delays.length - 1)] ?? 1000;
      log.warn('retrying after failure', {
        label,
        attempt,
        attempts,
        delayMs: delay,
        error,
      });
      await sleep(delay);
    }
  }
  throw lastError;
}
