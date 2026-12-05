import request from 'supertest';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { AuditLog } from '../src/models/audit-log.js';
import { Notification } from '../src/models/notification.js';
import { RefreshToken } from '../src/models/refresh-token.js';
import { TutoringSession } from '../src/models/tutoring-session.js';
import { User } from '../src/models/user.js';
import { setupTestApp, type TestHarness } from './helpers/app.js';
import { bearer, createTestCategory, createTestTutor, createTestUser, DEFAULT_PASSWORD, loginAs, type ErrorBody } from './helpers/factories.js';

let t: TestHarness;
let adminToken: string;
let adminId: string;

beforeAll(async () => {
  t = await setupTestApp();
  adminId = (await createTestUser(t.deps, { username: 'au.admin', roles: ['admin'] })).id;
  adminToken = (await loginAs(t.adminApp, 'au.admin')).accessToken;
});

afterAll(async () => {
  await t.close();
});

const admin = {
  get: (p: string) => request(t.adminApp).get(`/api/v1${p}`).set('Authorization', bearer(adminToken)),
  post: (p: string, body: object = {}) => request(t.adminApp).post(`/api/v1${p}`).set('Authorization', bearer(adminToken)).send(body),
  patch: (p: string, body: object = {}) => request(t.adminApp).patch(`/api/v1${p}`).set('Authorization', bearer(adminToken)).send(body),
};
const errorCode = (res: request.Response) => (res.body as ErrorBody).error.code;

interface AdminUser {
  id: string;
  username: string;
  fullName: string;
  studentId?: string;
  status: string;
  roles: string[];
  wallet: { balance: number };
  lastLoginAt?: string;
}

describe('finding users', () => {
  it('searches by name, username or student ID and filters by role and status; never lists system accounts', async () => {
    const ref = await createTestUser(t.deps, { username: 'au.referrer', fullName: 'Rita Referrer' });
    await createTestUser(t.deps, { username: 'au.find', fullName: 'Felicity Findme', studentId: '202477777', extra: { referral: { referredBy: ref.user._id } } });
    await createTestTutor(t.deps, { username: 'au.tutor.find', fullName: 'Tomas Findme' });
    await createTestUser(t.deps, { username: 'au.system', fullName: 'Findme System', roles: ['system'] });

    const byName = (await admin.get('/admin/users').query({ q: 'findme' })).body as { items: AdminUser[]; total: number };
    expect(byName.items.map((u) => u.username).sort()).toEqual(['au.find', 'au.tutor.find']);
    expect(byName.total).toBe(2);
    expect(((await admin.get('/admin/users').query({ q: '2024-77777' })).body as { items: AdminUser[] }).items.map((u) => u.username)).toEqual(['au.find']);
    expect(((await admin.get('/admin/users').query({ q: 'findme', role: 'tutor' })).body as { items: AdminUser[] }).items.map((u) => u.username)).toEqual([
      'au.tutor.find',
    ]);

    const found = byName.items.find((u) => u.username === 'au.find')!;
    const detail = await admin.get(`/admin/users/${found.id}`);
    expect(detail.body).toMatchObject({
      user: { username: 'au.find', studentId: '202477777', wallet: { balance: 0 }, referredBy: { id: ref.id }, stats: { bookings: 0, pendingCashouts: 0 } },
    });
    expect(JSON.stringify(detail.body)).not.toMatch(/passwordHash|tokenVersion/);
    expect((await admin.get('/admin/users/0123456789abcdef01234567')).status).toBe(404);
  });
});

describe('correcting a profile', () => {
  it('fixes the name (and the tutor’s search text), clears fields with null, and audits before and after', async () => {
    const tutor = await createTestTutor(t.deps, { username: 'au.rename', fullName: 'Jon Misspelt' });
    const category = await createTestCategory();
    const [session] = await TutoringSession.create([{ tutor: tutor.user._id, category: category._id, title: 'Physics 1', priceHoney: 50, searchText: 'physics 1 jon misspelt' }]);

    const res = await admin.patch(`/admin/users/${tutor.id}`, { fullName: 'John Spelled', email: 'john@example.com', yearLevel: null });
    expect(res.status, JSON.stringify(res.body)).toBe(200);
    expect(res.body).toMatchObject({ user: { fullName: 'John Spelled', email: 'john@example.com' } });
    expect((res.body as { user: { yearLevel?: number } }).user.yearLevel).toBeUndefined();
    const text = (await TutoringSession.findById(session!._id).select('+searchText').lean())!.searchText;
    expect(text).toContain('john spelled');
    expect(await AuditLog.findOne({ action: 'user.updated', 'target.id': tutor.user._id }).lean()).toMatchObject({
      actor: expect.anything() as unknown,
      details: { before: { fullName: 'Jon Misspelt', yearLevel: 2 }, after: { fullName: 'John Spelled', yearLevel: null } },
    });
  });

  it('refuses a student ID another account has, an empty change, and fields that have their own door', async () => {
    const a = await createTestUser(t.deps, { username: 'au.id.a', studentId: '202488881' });
    await createTestUser(t.deps, { username: 'au.id.b', studentId: '202488882' });
    expect(errorCode(await admin.patch(`/admin/users/${a.id}`, { studentId: '2024-88882' }))).toBe('student_id_registered');
    expect(errorCode(await admin.patch(`/admin/users/${a.id}`, {}))).toBe('nothing_to_change');
    expect(errorCode(await admin.patch(`/admin/users/${a.id}`, { wallet: { balance: 9999 } }))).toBe('validation_failed');
    expect(errorCode(await admin.patch(`/admin/users/${a.id}`, { roles: ['admin'] }))).toBe('validation_failed');
    expect((await admin.patch('/admin/users/0123456789abcdef01234567', { fullName: 'Nobody Here' })).status).toBe(404);
  });
});

describe('deactivating and resetting', () => {
  it('deactivation signs the user out everywhere at once and blocks login; reactivation lets them back', async () => {
    const u = await createTestUser(t.deps, { username: 'au.off' });
    const session = await loginAs(t.app, 'au.off');
    expect(errorCode(await admin.post(`/admin/users/${u.id}/status`, { status: 'deactivated' }))).toBe('validation_failed');

    const off = await admin.post(`/admin/users/${u.id}/status`, { status: 'deactivated', reason: 'Asked to close the account' });
    expect(off.body).toMatchObject({ user: { status: 'deactivated' } });
    expect((await request(t.app).get('/api/v1/me').set('Authorization', bearer(session.accessToken))).status).toBe(401);
    expect(await RefreshToken.countDocuments({ user: u.id, revokedAt: null })).toBe(0);
    const login = await request(t.app).post('/api/v1/auth/login').send({ username: 'au.off', password: DEFAULT_PASSWORD });
    expect(errorCode(login)).toBe('account_deactivated');
    expect(await AuditLog.findOne({ action: 'user.deactivated', 'target.id': u.user._id }).lean()).toMatchObject({ details: { reason: 'Asked to close the account' } });

    await admin.post(`/admin/users/${u.id}/status`, { status: 'active', reason: 'Came back next term' }).expect(200);
    await loginAs(t.app, 'au.off');
  });

  it('an admin can’t deactivate their own account', async () => {
    const res = await admin.post(`/admin/users/${adminId}/status`, { status: 'deactivated', reason: 'Testing myself' });
    expect(res.status).toBe(403);
  });

  it('a password reset gives a one-time password, shown once, and forces a new one at login', async () => {
    const u = await createTestUser(t.deps, { username: 'au.forgot' });
    const old = await loginAs(t.app, 'au.forgot');
    const res = await admin.post(`/admin/users/${u.id}/reset-password`);
    expect(res.status).toBe(200);
    expect(res.headers['cache-control']).toBe('no-store');
    const { temporaryPassword } = res.body as { temporaryPassword: string };
    expect(temporaryPassword).toHaveLength(16);

    expect((await request(t.app).get('/api/v1/me').set('Authorization', bearer(old.accessToken))).status).toBe(401);
    expect(errorCode(await request(t.app).post('/api/v1/auth/login').send({ username: 'au.forgot', password: DEFAULT_PASSWORD }))).toBe('invalid_credentials');
    const fresh = await loginAs(t.app, 'au.forgot', temporaryPassword);
    expect(fresh.user.mustChangePassword).toBe(true);
    const audit = await AuditLog.findOne({ action: 'user.password_reset', 'target.id': u.user._id }).lean();
    expect(JSON.stringify(audit)).not.toContain(temporaryPassword);

    const otherAdmin = await createTestUser(t.deps, { username: 'au.admin2', roles: ['admin'] });
    expect((await admin.post(`/admin/users/${otherAdmin.id}/reset-password`)).status).toBe(403);
  });
});

describe('Honey corrections', () => {
  it('adds or takes Honey with a reason, tells the user, and shows in their ledger', async () => {
    const u = await createTestUser(t.deps, { username: 'au.honey' });
    expect(errorCode(await admin.post(`/admin/users/${u.id}/honey-adjust`, { honey: 50, reason: '' }))).toBe('validation_failed');

    const add = await admin.post(`/admin/users/${u.id}/honey-adjust`, { honey: 50, reason: 'GCash paid but top-up failed' });
    expect(add.body).toEqual({ wallet: { balance: 50, cashable: 0, cashoutHeld: 0 } });
    expect(await Notification.findOne({ user: u.id, type: 'wallet.adjusted' }).lean()).toMatchObject({
      title: '+50 Honey from SkillHive',
      body: 'Balance correction: GCash paid but top-up failed',
    });

    expect(errorCode(await admin.post(`/admin/users/${u.id}/honey-adjust`, { honey: -80, reason: 'Too much taken back' }))).toBe('not_enough_honey');
    await admin.post(`/admin/users/${u.id}/honey-adjust`, { honey: -20, reason: 'Duplicate correction' }).expect(200);

    const ledger = (await admin.get(`/admin/users/${u.id}/transactions`)).body as { items: { type: string; amount: number; note: string }[] };
    expect(ledger.items.map((l) => [l.type, l.amount, l.note])).toEqual([
      ['admin_adjust', -20, 'Duplicate correction'],
      ['admin_adjust', 50, 'GCash paid but top-up failed'],
    ]);
    expect(await User.findById(u.id).lean()).toMatchObject({ wallet: { balance: 30 } });
    expect((await admin.post('/admin/users/0123456789abcdef01234567/honey-adjust', { honey: 5, reason: 'Nobody at all' })).status).toBe(404);
  });
});
