import { readdir, readFile } from 'node:fs/promises';
import path from 'node:path';
import sharp from 'sharp';
import request from 'supertest';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { AuditLog } from '../src/models/audit-log.js';
import { Mission } from '../src/models/mission.js';
import { MissionProgress } from '../src/models/mission-progress.js';
import { Notification } from '../src/models/notification.js';
import { PointsEntry } from '../src/models/points-entry.js';
import { ReconciliationLog } from '../src/models/reconciliation-log.js';
import { Registration } from '../src/models/registration.js';
import { User } from '../src/models/user.js';
import { approveRegistration, rejectRegistration } from '../src/modules/registrations/registrations.service.js';
import { setupTestApp, type TestHarness } from './helpers/app.js';
import { createTestUser, loginAs, seedRoster, testImage, type ErrorBody } from './helpers/factories.js';

let t: TestHarness;
let adminId: string;

beforeAll(async () => {
  t = await setupTestApp();
  adminId = (await createTestUser(t.deps, { username: 'reg.admin', roles: ['admin'] })).id;
  await seedRoster([
    { studentId: '202400008', fullName: 'Maria Clara Dela Cruz', course: 'BSIT', yearLevel: 2, college: 'CCS' },
    { studentId: '202400009', fullName: 'Jose Rizal Mercado', course: 'BSCS', yearLevel: 3, college: 'CCS' },
    { studentId: '202400010', fullName: 'Andres Bonifacio', course: 'BSA', yearLevel: 1, college: 'CBA' },
    { studentId: '202400011', fullName: 'Gabriela Silang', course: 'BSN', yearLevel: 4, college: 'CON' },
    { studentId: '202400012', fullName: 'Juan Luna', course: 'BSIT', yearLevel: 2, college: 'CCS' },
  ]);
});

afterAll(async () => {
  await t.close();
});

const review = () => ({ adminId, meta: { ip: '100.64.0.1' } });
const errorCode = (res: request.Response) => (res.body as ErrorBody).error.code;

interface Form {
  studentId: string;
  fullName: string;
  course: string;
  yearLevel: string;
  college: string;
  username: string;
  password: string;
  email?: string;
  wantsToTutor?: string;
  referralCode?: string;
}

function register(form: Form, photo?: Buffer, filename = 'id.png') {
  const req = request(t.app).post('/api/v1/auth/register');
  for (const [key, value] of Object.entries(form) as [string, string][]) req.field(key, value);
  if (photo) req.attach('idPhoto', photo, filename);
  return req;
}

const form = (overrides: Partial<Form> = {}): Form => ({
  studentId: '2024-00008',
  fullName: 'Maria Clara Dela Cruz',
  course: 'BS IT',
  yearLevel: '2',
  college: 'CCS',
  username: 'maria.clara',
  password: 'honeybee123',
  ...overrides,
});

const status = (username: string, studentId: string) =>
  request(t.app).post('/api/v1/auth/registration-status').send({ username, studentId });

describe('sign-up', () => {
  it('stores a pending sign-up with its roster matches, without telling the applicant the score', async () => {
    const res = await register(form({ email: 'Maria@Example.com', wantsToTutor: 'true' }), await testImage('jpeg', true), 'id.jpg');
    expect(res.status, JSON.stringify(res.body)).toBe(201);
    expect(res.body).toEqual({ registration: { id: expect.any(String) as unknown, status: 'pending', submittedAt: expect.any(String) as unknown } });

    const reg = await Registration.findOne({ username: 'maria.clara' }).select('+passwordHash').lean();
    expect(reg).toMatchObject({ studentId: '202400008', email: 'maria@example.com', wantsToTutor: true, bestScore: 100 });
    expect(reg?.passwordHash).toMatch(/^\$2[aby]\$/);
    expect(reg?.rosterMatches[0]?.reasons).toContain('student_id');

    // The ID photo was re-encoded to WebP under a random name, with its EXIF removed.
    const files = await readdir(path.join(t.uploadsDir, 'ids'));
    expect(files).toHaveLength(1);
    expect(reg?.idPhotoPath).toBe(`ids/${files[0]}`);
    // Read into memory first: libvips keeps files it opened by path locked on Windows.
    const meta = await sharp(await readFile(path.join(t.uploadsDir, 'ids', files[0]!))).metadata();
    expect(meta.format).toBe('webp');
    expect(meta.exif).toBeUndefined();
  });

  it('refuses a second pending sign-up for the same student ID, however it is typed', async () => {
    const res = await register(form({ studentId: '2024 00008', username: 'maria.again' }));
    expect(res.status).toBe(409);
    expect(errorCode(res)).toBe('registration_pending');
  });

  it('refuses a username that is taken by an account or a pending sign-up', async () => {
    await createTestUser(t.deps, { username: 'taken.name' });
    expect(errorCode(await register(form({ studentId: '202400009', username: 'taken.name' })))).toBe('username_taken');
    expect(errorCode(await register(form({ studentId: '202400009', username: 'Maria.Clara' })))).toBe('username_taken');
  });

  it('refuses a student ID that already has an account', async () => {
    await createTestUser(t.deps, { username: 'has.account', studentId: '202400077' });
    const res = await register(form({ studentId: '2024-00077', username: 'second.try' }));
    expect(res.status).toBe(409);
    expect(errorCode(res)).toBe('student_id_registered');
  });

  it('checks the form fields', async () => {
    const res = await register(form({ studentId: '!!', username: 'a', password: 'short', yearLevel: '9' }));
    expect(res.status).toBe(400);
    const paths = new Set(((res.body as ErrorBody).error.details as { path: string }[]).map((d) => d.path));
    expect([...paths].sort()).toEqual(['password', 'studentId', 'username', 'yearLevel']);
  });

  it('refuses a file that is not an image, and one over 5 MB', async () => {
    const fake = await register(form({ studentId: '202400010', username: 'andres' }), Buffer.from('%PDF-1.7 not an image'), 'id.png');
    expect(fake.status).toBe(400);
    expect(errorCode(fake)).toBe('invalid_image');

    const huge = await register(form({ studentId: '202400010', username: 'andres' }), Buffer.alloc(5 * 1024 * 1024 + 1), 'id.png');
    expect(huge.status).toBe(413);
    expect(errorCode(huge)).toBe('file_too_large');
    expect(await Registration.exists({ username: 'andres' })).toBeNull();
  });

  it('refuses an unknown referral code', async () => {
    const res = await register(form({ studentId: '202400010', username: 'andres', referralCode: 'NOPE1234' }));
    expect(res.status).toBe(400);
    expect(errorCode(res)).toBe('invalid_referral_code');
  });
});

describe('status check and login before review', () => {
  it('shows "pending" only when both the username and student ID match', async () => {
    const ok = await status('maria.clara', '2024-00008');
    expect(ok.status).toBe(200);
    expect(ok.body).toMatchObject({ registration: { status: 'pending' } });
    expect((await status('maria.clara', '202400009')).status).toBe(404);
  });

  it('answers a login with the sign-up password with "still waiting"', async () => {
    const res = await request(t.app).post('/api/v1/auth/login').send({ username: 'maria.clara', password: 'honeybee123' });
    expect(res.status).toBe(403);
    expect(errorCode(res)).toBe('registration_pending');

    const wrong = await request(t.app).post('/api/v1/auth/login').send({ username: 'maria.clara', password: 'wrong12345' });
    expect(wrong.status).toBe(401);
    expect(errorCode(wrong)).toBe('invalid_credentials');
  });
});

describe('admin review', () => {
  it('approval creates an account that can log in with the sign-up password; a Forager Bee is a tutor', async () => {
    const reg = await Registration.findOne({ username: 'maria.clara' }).lean();
    const { userId } = await approveRegistration(t.deps, String(reg!._id), review());

    const user = await User.findById(userId).lean();
    // Maria signed up as a Forager Bee (wantsToTutor), so she can teach from the start.
    expect(user).toMatchObject({ username: 'maria.clara', studentId: '202400008', roles: ['learner', 'tutor'], status: 'active' });
    expect(user?.tutorProfile?.approvedAt).toBeInstanceOf(Date);
    expect(user?.referral?.code).toMatch(/^[A-Z2-9]{8}$/);

    const body = await loginAs(t.app, 'maria.clara', 'honeybee123');
    expect(body.user.username).toBe('maria.clara');
    expect((await status('maria.clara', '202400008')).body).toMatchObject({ registration: { status: 'approved' } });

    expect(await ReconciliationLog.exists({ registration: reg!._id, action: 'approved' })).toBeTruthy();
    expect(await AuditLog.exists({ action: 'registration.approved', 'target.id': reg!._id })).toBeTruthy();
  });

  it('a sign-up can be reviewed only once', async () => {
    const reg = await Registration.findOne({ username: 'maria.clara' }).lean();
    await expect(approveRegistration(t.deps, String(reg!._id), review())).rejects.toMatchObject({ code: 'registration_not_pending' });
    await expect(rejectRegistration(t.deps, String(reg!._id), { ...review(), note: 'x' })).rejects.toMatchObject({
      code: 'registration_not_pending',
    });
  });

  it('records who referred the new account', async () => {
    const maria = await User.findOne({ username: 'maria.clara' }).lean();
    const res = await register(form({ studentId: '202400009', fullName: 'Jose Rizal Mercado', username: 'pepe', referralCode: maria!.referral!.code! }));
    expect(res.status).toBe(201);
    const { userId } = await approveRegistration(t.deps, (res.body as { registration: { id: string } }).registration.id, review());
    const pepe = await User.findById(userId).lean();
    expect(String(pepe?.referral?.referredBy)).toBe(String(maria!._id));
    expect(pepe?.roles).toEqual(['learner']); // an Apprentice Bee sign-up

    // Maria hears about it, and her "Refer a friend" mission counts it; no points by default (Q6).
    expect(await Notification.findOne({ user: maria!._id, type: 'referral.joined' }).lean()).toMatchObject({
      body: 'Jose Rizal Mercado signed up with your referral code.',
    });
    const refer = await Mission.findOne({ key: 'weekly-refer' }).lean();
    expect(await MissionProgress.findOne({ user: maria!._id, mission: refer!._id }).lean()).toMatchObject({ count: 1 });
    expect((await User.findById(maria!._id).lean())!.points).toBe(0);
  });

  it('pays referral points when REFERRAL_REWARD_POINTS is set', async () => {
    const rewarding = { ...t.deps, config: { ...t.config, business: { ...t.config.business, referralRewardPoints: 30 } } };
    const maria = await User.findOne({ username: 'maria.clara' }).lean();
    const res = await register(form({ studentId: '202400013', fullName: 'Emilio Aguinaldo', username: 'emilio', referralCode: maria!.referral!.code! }));
    const { userId } = await approveRegistration(rewarding, (res.body as { registration: { id: string } }).registration.id, review());

    expect((await User.findById(maria!._id).lean())!.points).toBe(30);
    expect(await PointsEntry.find({ user: maria!._id }).lean()).toEqual([
      expect.objectContaining({ delta: 30, reason: 'referral', idempotencyKey: `referral:${String(userId)}`, balanceAfter: 30 }),
    ]);
    const note = await Notification.findOne({ user: maria!._id, type: 'referral.joined', 'data.userId': String(userId) }).lean();
    expect(note!.body).toBe('Emilio Aguinaldo signed up with your referral code. +30 points for you.');
  });

  it('rejection needs a note, which the applicant sees; they may then sign up again', async () => {
    const res = await register(form({ studentId: '202400011', fullName: 'Gabriela Silang', username: 'gabriela' }));
    const id = (res.body as { registration: { id: string } }).registration.id;

    await expect(rejectRegistration(t.deps, id, { ...review(), note: '  ' })).rejects.toMatchObject({ code: 'note_required' });
    await rejectRegistration(t.deps, id, { ...review(), note: 'The ID photo is blurry.' });

    const check = await status('gabriela', '202400011');
    expect(check.body).toMatchObject({ registration: { status: 'rejected', note: 'The ID photo is blurry.' } });

    const login = await request(t.app).post('/api/v1/auth/login').send({ username: 'gabriela', password: 'honeybee123' });
    expect(login.status).toBe(403);
    expect(login.body).toMatchObject({ error: { code: 'registration_rejected', details: { note: 'The ID photo is blurry.' } } });

    const again = await register(form({ studentId: '202400011', fullName: 'Gabriela Silang', username: 'gabriela' }));
    expect(again.status).toBe(201);
    expect((await status('gabriela', '202400011')).body).toMatchObject({ registration: { status: 'pending' } });
  });

  it('a weak match (no student-ID match) stays well below the bulk-approval line', async () => {
    const res = await register(form({ studentId: '202488888', fullName: 'Juan Luna', username: 'juan.luna' }));
    expect(res.status).toBe(201);
    const reg = await Registration.findOne({ username: 'juan.luna' }).lean();
    expect(reg?.bestScore).toBeLessThanOrEqual(50);
    expect(reg?.bestScore).toBeGreaterThan(0);
  });
});
