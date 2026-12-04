import { spawn } from 'node:child_process';
import path from 'node:path';
import request from 'supertest';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { User } from '../src/models/user.js';
import { setupTestApp, type TestHarness } from './helpers/app.js';
import { baseTestEnv } from './helpers/config.js';
import { bearer, type LoginBody } from './helpers/factories.js';
import { testDatabaseUri } from './helpers/mongo.js';

const backendDir = path.resolve(import.meta.dirname, '..');
const databaseUri = testDatabaseUri('admin');
let t: TestHarness;

beforeAll(async () => {
  t = await setupTestApp({}, databaseUri);
});

afterAll(async () => {
  await t.close();
});

/** Runs the real script (as `npm run create-admin` would) against this file's database. */
function createAdmin(...args: string[]): Promise<{ code: number | null; out: string }> {
  return new Promise((resolve, reject) => {
    const child = spawn(process.execPath, ['--import', 'tsx', 'src/scripts/create-admin.ts', ...args], {
      cwd: backendDir,
      env: { ...process.env, ...baseTestEnv, MONGODB_URI: databaseUri },
    });
    let out = '';
    child.stdout.on('data', (d: Buffer) => (out += d.toString()));
    child.stderr.on('data', (d: Buffer) => (out += d.toString()));
    child.on('error', reject);
    child.on('close', (code) => resolve({ code, out }));
  });
}

const temporaryPassword = (out: string) => /Temporary password \(shown once\): (\S+)/.exec(out)?.[1];

// Each test starts the script under tsx, which is slow while the rest of the suite runs alongside.
describe('create-admin script', { timeout: 90_000 }, () => {
  it('creates an admin who must choose a new password at first login', async () => {
    const { code, out } = await createAdmin('--username', 'hiveadmin', '--name', 'Hive Admin');
    expect(code, out).toBe(0);
    const password = temporaryPassword(out);
    expect(password).toHaveLength(16);

    const user = await User.findOne({ username: 'hiveadmin' }).lean();
    expect(user).toMatchObject({ roles: ['admin'], mustChangePassword: true, fullName: 'Hive Admin' });

    const login = await request(t.adminApp).post('/api/v1/auth/login').send({ username: 'hiveadmin', password });
    expect(login.status).toBe(200);
    const body = login.body as LoginBody;
    expect(body.user.mustChangePassword).toBe(true);
    const changed = await request(t.adminApp)
      .post('/api/v1/auth/change-password')
      .set('Authorization', bearer(body.accessToken))
      .send({ currentPassword: password, newPassword: 'adminHoney789' });
    expect(changed.status).toBe(200);
  });

  it('refuses to overwrite an existing account without --reset', async () => {
    const { code, out } = await createAdmin('--username', 'hiveadmin', '--name', 'Someone');
    expect(code).toBe(1);
    expect(out).toMatch(/already exists/);
  });

  it('--reset gives a new temporary password and signs the admin out everywhere', async () => {
    const before = await request(t.adminApp).post('/api/v1/auth/login').send({ username: 'hiveadmin', password: 'adminHoney789' });
    const { accessToken } = before.body as LoginBody;

    const { code, out } = await createAdmin('--username', 'hiveadmin', '--reset');
    expect(code, out).toBe(0);
    expect((await request(t.adminApp).get('/api/v1/me').set('Authorization', bearer(accessToken))).status).toBe(401);

    const login = await request(t.adminApp).post('/api/v1/auth/login').send({ username: 'hiveadmin', password: temporaryPassword(out) });
    expect(login.status).toBe(200);
    expect((login.body as LoginBody).user.mustChangePassword).toBe(true);
  });

  it('refuses to reset a non-admin account', async () => {
    await User.create({ username: 'just.a.bee', passwordHash: 'x', fullName: 'Just A Bee' });
    const { code, out } = await createAdmin('--username', 'just.a.bee', '--reset');
    expect(code).toBe(1);
    expect(out).toMatch(/not an admin/);
  });
});
