import assert from 'node:assert/strict';
import { test } from 'node:test';
import { ConfigError, parseAppConfig, parseEnv } from '../src/config.js';

test('parseEnv applies local defaults and treats empty strings as unset', () => {
  const env = parseEnv({ API_TOKEN: '' });
  assert.equal(env.rsshubBaseUrl, 'http://rsshub:1200');
  assert.equal(env.port, 8787);
  assert.equal(env.timezone, 'Asia/Shanghai');
  assert.equal(env.apiToken, undefined);
});

test('parseEnv validates URLs and ports', () => {
  assert.throws(() => parseEnv({ RSSHUB_BASE_URL: 'not a url' }), ConfigError);
  assert.throws(() => parseEnv({ PORT: 'abc' }), ConfigError);
});

test('parseAppConfig applies defaults and validates crons/timezone', () => {
  const config = parseAppConfig({
    authors: [{ name: '派大星皮皮', zhihuId: 'xiao-peng-61-47' }],
  });
  assert.deepEqual(config.authors[0]?.sources, ['activities']);
  assert.deepEqual(config.authors[0]?.includeTypes, ['answer', 'article', 'pin']);
  assert.equal(config.ingestCron, '0 * * * *');

  assert.throws(
    () => parseAppConfig({ timezone: 'Mars/Olympus', authors: [{ name: 'a', zhihuId: 'b' }] }),
    ConfigError,
  );
  assert.throws(
    () => parseAppConfig({ ingestCron: 'not a cron', authors: [{ name: 'a', zhihuId: 'b' }] }),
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
