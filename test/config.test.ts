import assert from 'node:assert/strict';
import { test } from 'node:test';
import { ConfigError, parseAppConfig, parseEnv } from '../src/config.js';

test('parseEnv applies local defaults and treats empty strings as unset', () => {
  const env = parseEnv({ SMTP_USER: '', API_TOKEN: '' });
  assert.equal(env.rsshubBaseUrl, 'http://rsshub:1200');
  assert.equal(env.llm.baseUrl, 'https://opencode.ai/inference/openai/v1');
  assert.equal(env.llm.model, 'deepseek-v4.1-flash');
  assert.equal(env.port, 8787);
  assert.equal(env.timezone, 'Asia/Shanghai');
  assert.equal(env.apiToken, undefined);
  assert.equal(env.smtp.port, 465);
  assert.equal(env.smtp.secure, true);
});

test('parseEnv validates SMTP_SECURE and URLs', () => {
  assert.throws(() => parseEnv({ SMTP_SECURE: 'sometimes' }), ConfigError);
  assert.throws(() => parseEnv({ LLM_BASE_URL: 'not a url' }), ConfigError);
  assert.throws(() => parseEnv({ PORT: 'abc' }), ConfigError);
});

test('parseEnv derives MAIL_TO from MAIL_FROM', () => {
  const env = parseEnv({ SMTP_USER: 'a@163.com', SMTP_PASS: 'x', MAIL_FROM: 'a@163.com' });
  assert.equal(env.smtp.to, 'a@163.com');
});

test('parseAppConfig applies defaults and validates crons/timezone', () => {
  const config = parseAppConfig({
    authors: [{ name: '派大星皮皮', zhihuId: 'xiao-peng-61-47' }],
  });
  assert.deepEqual(config.authors[0]?.sources, ['activities']);
  assert.deepEqual(config.authors[0]?.includeTypes, ['answer', 'article', 'pin']);
  assert.equal(config.digestCron, '0 19 * * *');
  assert.equal(config.initialLookbackHours, 24);

  assert.throws(
    () => parseAppConfig({ timezone: 'Mars/Olympus', authors: [{ name: 'a', zhihuId: 'b' }] }),
    ConfigError,
  );
  assert.throws(
    () => parseAppConfig({ digestCron: 'not a cron', authors: [{ name: 'a', zhihuId: 'b' }] }),
    ConfigError,
  );
  assert.throws(() => parseAppConfig({ authors: [] }), ConfigError);
  assert.throws(() => parseAppConfig({ authors: [{ name: 'a', zhihuId: 'bad id!' }] }), ConfigError);
});

test('parseAppConfig allows extra feeds without authors', () => {
  const config = parseAppConfig({
    authors: [{ name: 'disabled', zhihuId: 'x', enabled: false }],
    extraFeeds: [{ name: 'blog', url: 'https://example.com/feed.xml' }],
  });
  assert.equal(config.extraFeeds.length, 1);
});

test('parseAppConfig rejects unsafe extra feed urls', () => {
  assert.throws(
    () =>
      parseAppConfig({
        authors: [{ name: 'a', zhihuId: 'b' }],
        extraFeeds: [{ name: 'x', url: 'file:///etc/passwd' }],
      }),
    ConfigError,
  );
});
