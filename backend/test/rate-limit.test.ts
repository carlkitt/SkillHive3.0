import request from 'supertest';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { setupTestApp, type TestHarness } from './helpers/app.js';
import { createTestUser, type ErrorBody } from './helpers/factories.js';

let t: TestHarness;

beforeAll(async () => {
  t = await setupTestApp({ RATE_LIMIT_LOGIN_PER_15_MIN: '3', RATE_LIMIT_AUTH_PER_15_MIN: '2' });
  await createTestUser(t.deps, { username: 'rl.target' });
});

afterAll(async () => {
  await t.close();
});

const login = (username: string, password = 'wrong12345') =>
  request(t.app).post('/api/v1/auth/login').send({ username, password });

describe('rate limits', () => {
  it('stops password guessing on one username after the limit', async () => {
    for (let i = 0; i < 3; i++) expect((await login('rl.target')).status).toBe(401);
    const blocked = await login('rl.target', 'honeybee123'); // even the right password waits
    expect(blocked.status).toBe(429);
    expect((blocked.body as ErrorBody).error.code).toBe('too_many_requests');
    expect(blocked.headers['ratelimit-policy']).toBeDefined();
  });

  it('counts per username, so one attacker cannot lock out everyone on the same network', async () => {
    expect((await login('rl.someone.else')).status).toBe(401);
  });

  it('limits sign-up, status checks and refresh per client', async () => {
    const status = () => request(t.app).post('/api/v1/auth/registration-status').send({ username: 'x', studentId: '202400001' });
    expect((await status()).status).toBe(404);
    expect((await status()).status).toBe(404);
    expect((await status()).status).toBe(429);
  });
});
