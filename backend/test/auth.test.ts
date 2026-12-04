import request from 'supertest';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { AuditLog } from '../src/models/audit-log.js';
import { RefreshToken } from '../src/models/refresh-token.js';
import { User } from '../src/models/user.js';
import { setupTestApp, type TestHarness } from './helpers/app.js';
import { bearer, createTestUser, loginAs, type ErrorBody, type LoginBody } from './helpers/factories.js';

let t: TestHarness;

beforeAll(async () => {
  t = await setupTestApp();
});

afterAll(async () => {
  await t.close();
});

const me = (token: string, app = t.app) => request(app).get('/api/v1/me').set('Authorization', bearer(token));
const refresh = (refreshToken: string, app = t.app) => request(app).post('/api/v1/auth/refresh').send({ refreshToken });
const errorCode = (res: request.Response) => (res.body as ErrorBody).error.code;

describe('login', () => {
  it('returns an access token, a refresh token and the signed-in user', async () => {
    const { username } = await createTestUser(t.deps, { username: 'login.ok' });
    const body = await loginAs(t.app, 'LOGIN.OK'); // usernames are case-insensitive
    expect(body.user).toMatchObject({ username, roles: ['learner'], mustChangePassword: false });
    expect(new Date(body.accessTokenExpiresAt).getTime() - t.clock.now().getTime()).toBeLessThanOrEqual(15 * 60_000);

    const res = await me(body.accessToken);
    expect(res.status).toBe(200);
    expect(res.body).toMatchObject({ user: { username } });

    const stored = await User.findOne({ username }).lean();
    expect(stored?.lastLoginAt).toBeInstanceOf(Date);
  });

  it('gives the same answer for a wrong password and an unknown username', async () => {
    await createTestUser(t.deps, { username: 'login.wrong' });
    const wrongPassword = await request(t.app).post('/api/v1/auth/login').send({ username: 'login.wrong', password: 'nope12345' });
    const unknownUser = await request(t.app).post('/api/v1/auth/login').send({ username: 'nobody.here', password: 'nope12345' });
    expect(wrongPassword.status).toBe(401);
    expect(unknownUser.status).toBe(401);
    expect(wrongPassword.body).toEqual(unknownUser.body);
    expect(errorCode(wrongPassword)).toBe('invalid_credentials');
  });

  it('tells a deactivated user why, but only after the right password', async () => {
    const { username } = await createTestUser(t.deps, { username: 'login.off', status: 'deactivated' });
    const wrong = await request(t.app).post('/api/v1/auth/login').send({ username, password: 'nope12345' });
    expect(errorCode(wrong)).toBe('invalid_credentials');
    const right = await request(t.app).post('/api/v1/auth/login').send({ username, password: 'honeybee123' });
    expect(right.status).toBe(403);
    expect(errorCode(right)).toBe('account_deactivated');
  });
});

describe('access tokens', () => {
  it('rejects a missing, malformed or tampered token', async () => {
    await createTestUser(t.deps, { username: 'tok.tamper' });
    const { accessToken } = await loginAs(t.app, 'tok.tamper');
    expect((await request(t.app).get('/api/v1/me')).status).toBe(401);
    expect((await me('not-a-jwt')).status).toBe(401);
    const [h, p, s] = accessToken.split('.');
    const forged = Buffer.from(JSON.stringify({ ...JSON.parse(Buffer.from(p!, 'base64url').toString()), tv: 99 })).toString('base64url');
    expect((await me(`${h}.${forged}.${s}`)).status).toBe(401);
  });

  it('expires after 15 minutes', async () => {
    await createTestUser(t.deps, { username: 'tok.expiry' });
    const { accessToken } = await loginAs(t.app, 'tok.expiry');
    t.clock.advanceMinutes(14);
    expect((await me(accessToken)).status).toBe(200);
    t.clock.advanceMinutes(2);
    const res = await me(accessToken);
    expect(res.status).toBe(401);
    expect(errorCode(res)).toBe('token_expired');
  });

  it('only works on the listener it was issued for', async () => {
    // A student who is also an admin can sign in on both listeners.
    await createTestUser(t.deps, { username: 'tok.admin', roles: ['learner', 'admin'] });
    const appTokens = await loginAs(t.app, 'tok.admin');
    const adminTokens = await loginAs(t.adminApp, 'tok.admin');
    expect((await me(appTokens.accessToken, t.adminApp)).status).toBe(401);
    expect((await me(adminTokens.accessToken, t.app)).status).toBe(401);
    expect((await refresh(appTokens.refreshToken, t.adminApp)).status).toBe(401);
    expect((await me(adminTokens.accessToken, t.adminApp)).status).toBe(200);
  });

  it('stops working at once when the account is deactivated', async () => {
    const { id } = await createTestUser(t.deps, { username: 'tok.deact' });
    const tokens = await loginAs(t.app, 'tok.deact');
    await User.updateOne({ _id: id }, { $set: { status: 'deactivated' } });
    expect((await me(tokens.accessToken)).status).toBe(401);
    expect((await refresh(tokens.refreshToken)).status).toBe(401);
  });
});

describe('refresh tokens', () => {
  it('rotate: each refresh gives a new pair and the old refresh token is spent', async () => {
    const { id } = await createTestUser(t.deps, { username: 'ref.rotate' });
    const first = await loginAs(t.app, 'ref.rotate');
    const res = await refresh(first.refreshToken);
    expect(res.status).toBe(200);
    const second = res.body as LoginBody;
    expect(second.refreshToken).not.toBe(first.refreshToken);
    expect((await me(second.accessToken)).status).toBe(200);

    const rows = await RefreshToken.find({ user: id }).lean();
    expect(rows).toHaveLength(2);
    expect(new Set(rows.map((r) => r.family)).size).toBe(1);
    // Only hashes are stored.
    expect(rows.map((r) => r.tokenHash)).not.toContain(first.refreshToken);
  });

  it('detect reuse: a spent token revokes the whole login, including the newest token', async () => {
    const { id } = await createTestUser(t.deps, { username: 'ref.reuse' });
    const first = await loginAs(t.app, 'ref.reuse');
    const second = (await refresh(first.refreshToken)).body as LoginBody;

    const replay = await refresh(first.refreshToken); // e.g. a stolen copy
    expect(replay.status).toBe(401);
    expect(errorCode(replay)).toBe('session_revoked');

    const legit = await refresh(second.refreshToken);
    expect(legit.status).toBe(401);

    const audit = await AuditLog.findOne({ action: 'auth.refresh_reuse_detected', actor: id }).lean();
    expect(audit).not.toBeNull();
  });

  it('reuse on one device leaves the user’s other logins alone', async () => {
    await createTestUser(t.deps, { username: 'ref.twodev' });
    const phone = await loginAs(t.app, 'ref.twodev');
    const laptop = await loginAs(t.app, 'ref.twodev');
    await refresh(phone.refreshToken);
    await refresh(phone.refreshToken); // reuse on the phone's family
    expect((await refresh(laptop.refreshToken)).status).toBe(200);
  });

  it('logout revokes the device’s refresh token', async () => {
    await createTestUser(t.deps, { username: 'ref.logout' });
    const tokens = await loginAs(t.app, 'ref.logout');
    const out = await request(t.app).post('/api/v1/auth/logout').send({ refreshToken: tokens.refreshToken });
    expect(out.status).toBe(204);
    const after = await refresh(tokens.refreshToken);
    expect(after.status).toBe(401);
    expect(errorCode(after)).toBe('unauthorized');
  });

  it('expire after 30 days', async () => {
    await createTestUser(t.deps, { username: 'ref.expire' });
    const tokens = await loginAs(t.app, 'ref.expire');
    t.clock.advanceDays(31);
    expect((await refresh(tokens.refreshToken)).status).toBe(401);
  });

  it('work exactly once, even when used twice at the same moment (and the second use ends that login)', async () => {
    await createTestUser(t.deps, { username: 'ref.race' });
    const tokens = await loginAs(t.app, 'ref.race');
    const results = await Promise.all([refresh(tokens.refreshToken), refresh(tokens.refreshToken)]);
    expect(results.map((r) => r.status).sort()).toEqual([200, 401]);
    // Strict on purpose: the app must send one refresh at a time (single-flight in the API client).
    const winner = results.find((r) => r.status === 200)!.body as LoginBody;
    expect((await refresh(winner.refreshToken)).status).toBe(401);
  });
});

describe('change password', () => {
  it('signs out every other device and returns a fresh session', async () => {
    const { id } = await createTestUser(t.deps, { username: 'pw.change' });
    const phone = await loginAs(t.app, 'pw.change');
    const laptop = await loginAs(t.app, 'pw.change');

    const res = await request(t.app)
      .post('/api/v1/auth/change-password')
      .set('Authorization', bearer(phone.accessToken))
      .send({ currentPassword: 'honeybee123', newPassword: 'newHoney456' });
    expect(res.status).toBe(200);
    const fresh = res.body as LoginBody;

    expect((await me(phone.accessToken)).status).toBe(401);
    expect((await me(laptop.accessToken)).status).toBe(401);
    expect((await refresh(laptop.refreshToken)).status).toBe(401);
    expect((await me(fresh.accessToken)).status).toBe(200);
    expect((await refresh(fresh.refreshToken)).status).toBe(200);

    await loginAs(t.app, 'pw.change', 'newHoney456');
    const old = await request(t.app).post('/api/v1/auth/login').send({ username: 'pw.change', password: 'honeybee123' });
    expect(old.status).toBe(401);
    expect(await AuditLog.exists({ action: 'auth.password_changed', actor: id })).toBeTruthy();
  });

  it('checks the current password and the new password’s strength', async () => {
    await createTestUser(t.deps, { username: 'pw.checks' });
    const { accessToken } = await loginAs(t.app, 'pw.checks');
    const send = (body: object) =>
      request(t.app).post('/api/v1/auth/change-password').set('Authorization', bearer(accessToken)).send(body);

    const wrong = await send({ currentPassword: 'wrong12345', newPassword: 'newHoney456' });
    expect(wrong.status).toBe(400);
    expect(errorCode(wrong)).toBe('wrong_password');
    expect(errorCode(await send({ currentPassword: 'honeybee123', newPassword: 'short1' }))).toBe('validation_failed');
    expect(errorCode(await send({ currentPassword: 'honeybee123', newPassword: 'onlyletters' }))).toBe('validation_failed');
    expect(errorCode(await send({ currentPassword: 'honeybee123', newPassword: 'honeybee123' }))).toBe('password_unchanged');
  });

  it('is the only thing an account flagged "must change password" can do', async () => {
    await createTestUser(t.deps, { username: 'pw.must', mustChangePassword: true });
    const tokens = await loginAs(t.app, 'pw.must');
    expect(tokens.user.mustChangePassword).toBe(true);

    expect((await me(tokens.accessToken)).status).toBe(200);
    const blocked = await request(t.app).get('/api/v1/users/lookup?q=bee').set('Authorization', bearer(tokens.accessToken));
    expect(blocked.status).toBe(403);
    expect(errorCode(blocked)).toBe('password_change_required');

    const changed = await request(t.app)
      .post('/api/v1/auth/change-password')
      .set('Authorization', bearer(tokens.accessToken))
      .send({ currentPassword: 'honeybee123', newPassword: 'newHoney456' });
    expect(changed.status).toBe(200);
    const fresh = changed.body as LoginBody;
    expect(fresh.user.mustChangePassword).toBe(false);
    const allowed = await request(t.app).get('/api/v1/users/lookup?q=bee').set('Authorization', bearer(fresh.accessToken));
    expect(allowed.status).toBe(200);
  });
});

describe('admin listener', () => {
  it('refuses accounts without the admin role', async () => {
    await createTestUser(t.deps, { username: 'adm.learner' });
    const res = await request(t.adminApp).post('/api/v1/auth/login').send({ username: 'adm.learner', password: 'honeybee123' });
    expect(res.status).toBe(403);
  });

  it('staff-only accounts cannot sign in on the public listener, and it never reveals their password is right', async () => {
    await createTestUser(t.deps, { username: 'adm.staff', roles: ['admin'] });
    const right = await request(t.app).post('/api/v1/auth/login').send({ username: 'adm.staff', password: 'honeybee123' });
    const wrong = await request(t.app).post('/api/v1/auth/login').send({ username: 'adm.staff', password: 'wrong12345' });
    expect(right.status).toBe(401);
    expect(right.body).toEqual(wrong.body);
    expect(errorCode(right)).toBe('invalid_credentials');
    // The admin listener lets them in.
    await loginAs(t.adminApp, 'adm.staff');
  });

  it('lets admins in and writes the login to the audit log', async () => {
    const { id } = await createTestUser(t.deps, { username: 'adm.ok', roles: ['admin'] });
    const tokens = await loginAs(t.adminApp, 'adm.ok');
    expect((await me(tokens.accessToken, t.adminApp)).status).toBe(200);
    expect(await AuditLog.exists({ action: 'auth.admin_login', actor: id })).toBeTruthy();
  });

  it('cuts off an admin whose role is removed, at once', async () => {
    const { id } = await createTestUser(t.deps, { username: 'adm.demoted', roles: ['admin'] });
    const tokens = await loginAs(t.adminApp, 'adm.demoted');
    await User.updateOne({ _id: id }, { $set: { roles: ['learner'] } });
    expect((await me(tokens.accessToken, t.adminApp)).status).toBe(403);
    expect((await refresh(tokens.refreshToken, t.adminApp)).status).toBe(401);
  });
});
