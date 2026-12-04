import { readdir } from 'node:fs/promises';
import path from 'node:path';
import sharp from 'sharp';
import request from 'supertest';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { setupTestApp, type TestHarness } from './helpers/app.js';
import { bearer, createTestUser, loginAs, testImage, type ErrorBody } from './helpers/factories.js';

let t: TestHarness;
let token: string;

beforeAll(async () => {
  t = await setupTestApp();
  await createTestUser(t.deps, { username: 'me.user', fullName: 'Hive Me', email: 'me@example.com' });
  token = (await loginAs(t.app, 'me.user')).accessToken;

  await createTestUser(t.deps, { username: 'ana.reyes', fullName: 'Ana Reyes', studentId: '202411111' });
  await createTestUser(t.deps, { username: 'ana.cruz', fullName: 'Ana Cruz' });
  await createTestUser(t.deps, { username: 'ana.gone', fullName: 'Ana Gone', status: 'deactivated' });
  await createTestUser(t.deps, { username: 'ana.admin', fullName: 'Ana Admin', roles: ['admin'] });
});

afterAll(async () => {
  await t.close();
});

const auth = (r: request.Test) => r.set('Authorization', bearer(token));
const errorCode = (res: request.Response) => (res.body as ErrorBody).error.code;

describe('/me', () => {
  it('returns the signed-in user with their own private fields', async () => {
    const res = await auth(request(t.app).get('/api/v1/me'));
    expect(res.status).toBe(200);
    expect(res.body).toMatchObject({
      user: { username: 'me.user', fullName: 'Hive Me', initials: 'HM', email: 'me@example.com', wallet: { balance: 0 }, avatarUrl: null },
    });
  });

  it('updates email and bio; null clears a field', async () => {
    const res = await auth(request(t.app).patch('/api/v1/me')).send({ email: 'New@Example.com', bio: 'I tutor calculus.' });
    expect(res.status).toBe(200);
    expect(res.body).toMatchObject({ user: { email: 'new@example.com', bio: 'I tutor calculus.' } });

    const cleared = await auth(request(t.app).patch('/api/v1/me')).send({ bio: null });
    expect((cleared.body as { user: { bio?: string } }).user.bio).toBeUndefined();
  });

  it('refuses changes to verified fields', async () => {
    for (const body of [{ fullName: 'Someone Else' }, { studentId: '1' }, { roles: ['admin'] }, { wallet: { balance: 1e6 } }]) {
      const res = await auth(request(t.app).patch('/api/v1/me')).send(body);
      expect(res.status).toBe(400);
    }
  });
});

describe('avatars', () => {
  it('stores a square WebP without metadata, serves it to signed-in users only, and replaces the old one', async () => {
    const first = await auth(request(t.app).post('/api/v1/me/avatar')).attach('avatar', await testImage('jpeg', true), 'me.jpg');
    expect(first.status).toBe(200);
    const url = (first.body as { user: { avatarUrl: string } }).user.avatarUrl;
    expect(url).toMatch(/^\/api\/v1\/files\/avatars\/[A-Za-z0-9_-]{22}\.webp$/);

    const file = await auth(request(t.app).get(url)).buffer(true);
    expect(file.status).toBe(200);
    expect(file.headers['content-type']).toBe('image/webp');
    const meta = await sharp(file.body as Buffer).metadata();
    expect([meta.width, meta.height]).toEqual([48, 48]); // cover-cropped square, never enlarged
    expect(meta.exif).toBeUndefined();

    expect((await request(t.app).get(url)).status).toBe(401);

    const second = await auth(request(t.app).post('/api/v1/me/avatar')).attach('avatar', await testImage('png'), 'me.png');
    expect(second.status).toBe(200);
    expect(await readdir(path.join(t.uploadsDir, 'avatars'))).toHaveLength(1);
  });

  it('needs a file', async () => {
    const res = await auth(request(t.app).post('/api/v1/me/avatar')).field('x', 'y');
    expect(res.status).toBe(400);
    expect(errorCode(res)).toBe('file_required');
  });

  it('never serves anything outside the uploads folder', async () => {
    for (const name of ['..%2F..%2Fpackage.json', '..%5C..%5Cpackage.json', 'missing.webp', 'AAAAAAAAAAAAAAAAAAAAAA.webp']) {
      const res = await auth(request(t.app).get(`/api/v1/files/avatars/${name}`));
      expect(res.status).toBe(404);
    }
  });

  it('keeps ID photos off the public listener entirely', async () => {
    const res = await auth(request(t.app).get('/api/v1/files/ids/AAAAAAAAAAAAAAAAAAAAAA.webp'));
    expect(res.status).toBe(404);
  });
});

describe('user lookup ("add friend")', () => {
  const lookup = (q: string) => auth(request(t.app).get('/api/v1/users/lookup').query({ q }));

  it('finds by part of a name, but not deactivated or admin accounts', async () => {
    const res = await lookup('ana');
    expect(res.status).toBe(200);
    const usernames = (res.body as { users: { username: string }[] }).users.map((u) => u.username).sort();
    expect(usernames).toEqual(['ana.cruz', 'ana.reyes']);
  });

  it('finds by exact username or student ID (dashes allowed), exact hits first', async () => {
    const byId = await lookup('2024-11111');
    expect((byId.body as { users: { username: string }[] }).users.map((u) => u.username)).toEqual(['ana.reyes']);
    const byName = await lookup('ANA.CRUZ');
    expect((byName.body as { users: { username: string }[] }).users[0]?.username).toBe('ana.cruz');
  });

  it('returns public fields only', async () => {
    const res = await lookup('ana.reyes');
    const user = (res.body as { users: Record<string, unknown>[] }).users[0]!;
    expect(Object.keys(user).sort()).toEqual(
      ['avatarUrl', 'beeType', 'college', 'course', 'equipped', 'fullName', 'id', 'initials', 'level', 'roles', 'username', 'yearLevel'].sort(),
    );
  });

  it('treats the query as text, not a pattern', async () => {
    const res = await lookup('.*');
    expect(res.status).toBe(200);
    expect((res.body as { users: unknown[] }).users).toEqual([]);
  });
});
