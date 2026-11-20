import nodemailer, { type Transporter } from 'nodemailer';
import type { Env } from './config.js';
import { logger as defaultLogger, type Logger } from './logger.js';
import { withRetry } from './retry.js';

export interface OutgoingMail {
  subject: string;
  html: string;
  text: string;
}

export interface Mailer {
  send(mail: OutgoingMail): Promise<string>;
  verify(): Promise<void>;
}

function isAuthError(error: unknown): boolean {
  const code = (error as { code?: string }).code ?? '';
  return code === 'EAUTH' || code === 'EENVELOPE' || code === 'EMESSAGE';
}

export function createMailer(env: Env, log: Logger = defaultLogger): Mailer {
  const { host, port, secure, user, pass, from, to } = env.smtp;
  if (!user || !pass || !from) {
    throw new Error('SMTP is not configured: SMTP_USER, SMTP_PASS and MAIL_FROM are required');
  }
  if (!to) throw new Error('MAIL_TO is empty and MAIL_FROM is not set');

  const transport: Transporter = nodemailer.createTransport({
    host,
    port,
    secure,
    auth: { user, pass },
    connectionTimeout: 15_000,
    greetingTimeout: 15_000,
    socketTimeout: 30_000,
    tls: { minVersion: 'TLSv1.2' },
  });

  return {
    async verify() {
      await transport.verify();
    },
    async send(mail) {
      const messageId = await withRetry(
        async () => {
          const info = await transport.sendMail({
            from: `ReadHub <${from}>`,
            to,
            subject: mail.subject,
            text: mail.text,
            html: mail.html,
            headers: {
              'X-ReadHub-Version': '0.1',
              'Auto-Submitted': 'auto-generated',
            },
          });
          return info.messageId;
        },
        {
          attempts: 3,
          delaysMs: [3000, 15_000],
          shouldRetry: (error) => !isAuthError(error),
          label: 'smtp send',
          log,
        },
      );
      log.info('email sent', { messageId, to, subject: mail.subject });
      return messageId;
    },
  };
}
