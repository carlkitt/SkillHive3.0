import request from 'supertest';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { withTransaction } from '../src/db/connect.js';
import { ApprovalBatch } from '../src/models/approval-batch.js';
import { AuditLog } from '../src/models/audit-log.js';
import { Notification } from '../src/models/notification.js';
import { PointsEntry } from '../src/models/points-entry.js';
import { ReconciliationLog } from '../src/models/reconciliation-log.js';
import { Registration } from '../src/models/registration.js';
import { RosterStudent } from '../src/models/roster-student.js';
import { User } from '../src/models/user.js';
import { changePoints } from '../src/modules/gamification/points.service.js';
import { registerSchema, submitRegistration } from '../src/modules/registrations/registrations.service.js';
import { setupTestApp, type TestHarness } from './helpers/app.js';
import { bearer, createTestCategory, createTestUser, loginAs, seedRoster, type ErrorBody } from './helpers/factories.js';

let t: TestHarness;
let adminToken: string;
let adminId: string;

beforeAll(async () => {
  // Referral points on, so undoing a batch has points to take back.
  t = await setupTestApp({ REFERRAL_REWARD_POINTS: '20' });
  adminId = (await createTestUser(t.deps, { username: 'ar.admin', roles: ['admin'] })).id;
  adminToken = (await loginAs(t.adminApp, 'ar.admin')).accessToken;
});

afterAll(async () => {
  await t.close();
});

const admin = {
  get: (path: string) => request(t.adminApp).get(`/api/v1${path}`).set('Authorization', bearer(adminToken)),
  post: (path: string, body: object = {}) => request(t.adminApp).post(`/api/v1${path}`).set('Authorization', bearer(adminToken)).send(body),
  patch: (path: string, body: object = {}) => request(t.adminApp).patch(`/api/v1${path}`).set('Authorization', bearer(adminToken)).send(body),
};
const errorCode = (res: request.Response) => (res.body as ErrorBody).error.code;

let n = 0;
/** A sign-up through the real service (roster matching included). `onRoster` adds the student to the roster first. */
async function signUp(options: { onRoster?: boolean; fullName?: string; referralCode?: string; username?: string } = {}) {
  n += 1;
  const studentId = `2025${String(n).padStart(5, '0')}`;
  const fullName = options.fullName ?? `Student Number ${n}`;
  if (options.onRoster) await seedRoster([{ studentId, fullName, course: 'BSIT', yearLevel: 2, college: 'CCS' }]);
  const input = registerSchema.parse({
    studentId,
    fullName,
    course: 'BSIT',
    yearLevel: '2',
    college: 'CCS',
    username: options.username ?? `ar.student${n}`,
    password: 'honeybee123',
    referralCode: options.referralCode,
  });
  const { id } = await submitRegistration(t.deps, input, undefined);
  return { id, studentId, username: input.username, fullName };
}

interface RegistrationBody {
  id: string;
  status: string;
  bestScore: number;
  strongMatch: boolean;
  topMatch: { rosterId: string; score: number; roster: { studentId: string } | null } | null;
  userId?: string;
  batchId?: string;
  linkedRosterId?: string;
}

interface BulkBody {
  batch: { id: string; approvedCount: number } | null;
  approved: { registrationId: string; userId: string; username: string }[];
  skipped: { registrationId: string; reason: string }[];
}

describe('review queue', () => {
  it('lists pending sign-ups with their best roster match, filtered and searchable', async () => {
    const strong = await signUp({ onRoster: true, fullName: 'Lorna Queue Strong' });
    const weak = await signUp({ fullName: 'Nobody Onroster Here' });

    const res = await admin.get('/admin/registrations').query({ limit: 50 });
    expect(res.status).toBe(200);
    const items = (res.body as { items: RegistrationBody[] }).items;
    const s = items.find((r) => r.id === strong.id)!;
    const w = items.find((r) => r.id === weak.id)!;
    expect(s).toMatchObject({ status: 'pending', bestScore: 100, strongMatch: true, topMatch: { score: 100, roster: { studentId: strong.studentId } } });
    expect(w).toMatchObject({ strongMatch: false, topMatch: null, bestScore: 0 });

    const strongOnly = (await admin.get('/admin/registrations').query({ minScore: 85, limit: 50 })).body as { items: RegistrationBody[] };
    expect(strongOnly.items.map((r) => r.id)).toContain(strong.id);
    expect(strongOnly.items.map((r) => r.id)).not.toContain(weak.id);

    const byName = (await admin.get('/admin/registrations').query({ q: 'queue strong' })).body as { items: RegistrationBody[] };
    expect(byName.items.map((r) => r.id)).toEqual([strong.id]);
    const byId = (await admin.get('/admin/registrations').query({ q: strong.studentId.replace(/^(\d{4})/, '$1-') })).body as { items: RegistrationBody[] };
    expect(byId.items.map((r) => r.id)).toEqual([strong.id]);
  });

  it('the detail shows every match, clashes with existing accounts, and the referrer', async () => {
    const referrer = await createTestUser(t.deps, { username: 'ar.referrer', extra: { referral: { code: 'REFDETAIL' } } });
    const reg = await signUp({ onRoster: true, referralCode: 'REFDETAIL' });
    await createTestUser(t.deps, { username: 'ar.clash.later' });
    const res = await admin.get(`/admin/registrations/${reg.id}`);
    expect(res.status).toBe(200);
    expect(res.body).toMatchObject({
      registration: {
        id: reg.id,
        matches: [{ score: 100, roster: { studentId: reg.studentId } }],
        conflicts: { usernameTaken: false, studentIdRegistered: false },
        referrer: { id: referrer.id, username: 'ar.referrer' },
        idPhotoUrl: null,
      },
    });
    expect((await admin.get('/admin/registrations/0123456789abcdef01234567')).status).toBe(404);
    expect((await admin.get('/admin/registrations/not-an-id')).status).toBe(404);
  });

  it('approve makes the account; reject needs a note; a reviewed sign-up can’t be reviewed again', async () => {
    const yes = await signUp({ onRoster: true });
    const no = await signUp();

    const approved = await admin.post(`/admin/registrations/${yes.id}/approve`, { note: 'Matches the roster' });
    expect(approved.status).toBe(200);
    const { userId, registration } = approved.body as { userId: string; registration: RegistrationBody };
    expect(registration).toMatchObject({ status: 'approved', userId });
    expect(await User.findById(userId).lean()).toMatchObject({ username: yes.username, studentId: yes.studentId, roles: ['learner'] });
    // The roster entry it matched is recorded as the link.
    expect(registration.linkedRosterId).toBe(registration.topMatch!.rosterId);
    await loginAs(t.app, yes.username, 'honeybee123');

    expect(errorCode(await admin.post(`/admin/registrations/${no.id}/reject`, {}))).toBe('validation_failed');
    const rejected = await admin.post(`/admin/registrations/${no.id}/reject`, { note: 'The ID photo is unreadable.' });
    expect(rejected.body).toMatchObject({ registration: { status: 'rejected', review: { note: 'The ID photo is unreadable.' } } });

    expect(errorCode(await admin.post(`/admin/registrations/${yes.id}/approve`))).toBe('registration_not_pending');
    expect(errorCode(await admin.post(`/admin/registrations/${no.id}/reject`, { note: 'Again' }))).toBe('registration_not_pending');
    expect(await AuditLog.countDocuments({ action: { $in: ['registration.approved', 'registration.rejected'] }, actor: adminId })).toBeGreaterThanOrEqual(2);
  });

  it('“Link other entry”: a hand-picked roster entry is scored, logged, and used on approval', async () => {
    // The student typed their ID wrong: no ID match, so the score stays low.
    const [entry] = await seedRoster([{ studentId: '209999999', fullName: 'Pia Linked Person', course: 'BSIT', yearLevel: 2, college: 'CCS' }]);
    const reg = await signUp({ fullName: 'Pia Linked Person' });
    const before = (await admin.get(`/admin/registrations/${reg.id}`)).body as { registration: RegistrationBody };
    expect(before.registration.bestScore).toBeLessThanOrEqual(50);

    const linked = await admin.post(`/admin/registrations/${reg.id}/link`, { rosterId: String(entry!._id) });
    expect(linked.status).toBe(200);
    expect(linked.body).toMatchObject({
      registration: { linkedRosterId: String(entry!._id), linkedRoster: { studentId: '209999999' }, strongMatch: false },
    });
    expect(await ReconciliationLog.findOne({ registration: reg.id, action: 'linked' }).lean()).toMatchObject({ roster: entry!._id });
    expect((await admin.post(`/admin/registrations/${reg.id}/link`, { rosterId: '0123456789abcdef01234567' })).status).toBe(404);

    await admin.post(`/admin/registrations/${reg.id}/approve`).expect(200);
    const log = await ReconciliationLog.findOne({ registration: reg.id, action: 'approved' }).lean();
    expect(String(log!.roster)).toBe(String(entry!._id));
  });
});

describe('bulk approval and undo', () => {
  it('approves only strong matches, skips clashes and weak ones, and records one batch', async () => {
    const a = await signUp({ onRoster: true });
    const b = await signUp({ onRoster: true });
    const weak = await signUp();
    const clash = await signUp({ onRoster: true });
    await createTestUser(t.deps, { username: clash.username }); // someone took the username meanwhile

    const res = await admin.post('/admin/registrations/bulk-approve', { registrationIds: [a.id, b.id, weak.id, clash.id] });
    expect(res.status).toBe(200);
    const body = res.body as BulkBody;
    expect(body.batch).toMatchObject({ approvedCount: 2 });
    expect(body.approved.map((x) => x.registrationId).sort()).toEqual([a.id, b.id].sort());
    expect(body.skipped).toEqual(
      expect.arrayContaining([
        expect.objectContaining({ registrationId: weak.id, reason: 'not_strong' }),
        expect.objectContaining({ registrationId: clash.id, reason: 'username_taken' }),
      ]),
    );
    const batch = await ApprovalBatch.findById(body.batch!.id).lean();
    expect(batch!.usersCreated).toHaveLength(2);
    expect((await Registration.findById(a.id).lean())!.batch?.toString()).toBe(body.batch!.id);
    expect(await AuditLog.countDocuments({ action: 'registration.bulk_approved', 'target.id': batch!._id })).toBe(1);

    // Nothing eligible: no batch.
    const none = (await admin.post('/admin/registrations/bulk-approve', { registrationIds: [weak.id] })).body as BulkBody;
    expect(none).toMatchObject({ batch: null, approved: [] });
  });

  it('undoing the newest batch deletes its unused accounts and puts the sign-ups back in the queue (exit check)', async () => {
    const referrer = await createTestUser(t.deps, { username: 'ar.ref.undo', extra: { referral: { code: 'REFUNDO1' } } });
    const a = await signUp({ onRoster: true, referralCode: 'REFUNDO1' });
    const b = await signUp({ onRoster: true });
    const res = (await admin.post('/admin/registrations/bulk-approve', { registrationIds: [a.id, b.id] })).body as BulkBody;
    const batchId = res.batch!.id;
    const userIds = res.approved.map((x) => x.userId);

    // The referrer was paid and told.
    expect(await User.findById(referrer.id).lean()).toMatchObject({ points: 20, pointsEarned: 20 });
    expect(await Notification.countDocuments({ user: referrer.id, type: 'referral.joined' })).toBe(1);

    const list = (await admin.get('/admin/registrations/batches')).body as { items: { id: string; isLatest: boolean }[] };
    expect(list.items[0]).toMatchObject({ id: batchId, isLatest: true });

    const undo = await admin.post(`/admin/registrations/batches/${batchId}/undo`);
    expect(undo.status).toBe(200);
    expect(undo.body).toMatchObject({ restored: 2, batch: { id: batchId, undoneAt: expect.any(String) as string } });

    expect(await User.countDocuments({ _id: { $in: userIds } })).toBe(0);
    for (const id of [a.id, b.id]) {
      const reg = await Registration.findById(id).lean();
      expect(reg).toMatchObject({ status: 'pending' });
      expect(reg!.user).toBeUndefined();
      expect(reg!.batch).toBeUndefined();
      expect(reg!.review?.at).toBeUndefined();
      expect(await ReconciliationLog.countDocuments({ registration: id, action: 'undone' })).toBe(1);
    }
    // Referral points taken back, with a ledger line; the Hall of Fame total falls back too.
    expect(await User.findById(referrer.id).lean()).toMatchObject({ points: 0, pointsEarned: 0 });
    expect(await PointsEntry.findOne({ user: referrer.id, delta: -20 }).lean()).toMatchObject({ reason: 'referral', balanceAfter: 0 });
    expect(await AuditLog.countDocuments({ action: 'registration.batch_undone', 'target.id': res.batch!.id })).toBe(1);

    expect(errorCode(await admin.post(`/admin/registrations/batches/${batchId}/undo`))).toBe('batch_already_undone');

    // The sign-ups can be approved again.
    const again = (await admin.post('/admin/registrations/bulk-approve', { registrationIds: [a.id, b.id] })).body as BulkBody;
    expect(again.batch).toMatchObject({ approvedCount: 2 });
  });

  it('an account that has been used blocks the undo', async () => {
    const a = await signUp({ onRoster: true });
    const res = (await admin.post('/admin/registrations/bulk-approve', { registrationIds: [a.id] })).body as BulkBody;
    await loginAs(t.app, a.username, 'honeybee123');
    const undo = await admin.post(`/admin/registrations/batches/${res.batch!.id}/undo`);
    expect(undo.status).toBe(409);
    expect(undo.body).toMatchObject({ error: { code: 'batch_in_use', details: { users: [{ username: a.username }] } } });
    expect(await User.exists({ username: a.username })).toBeTruthy();
  });

  it('only the newest batch can be undone, and not once a referrer spent the points', async () => {
    const older = (await admin.post('/admin/registrations/bulk-approve', { registrationIds: [(await signUp({ onRoster: true })).id] })).body as BulkBody;
    const referrer = await createTestUser(t.deps, { username: 'ar.ref.spent', extra: { referral: { code: 'REFSPENT' } } });
    const newer = (await admin.post('/admin/registrations/bulk-approve', { registrationIds: [(await signUp({ onRoster: true, referralCode: 'REFSPENT' })).id] }))
      .body as BulkBody;

    expect(errorCode(await admin.post(`/admin/registrations/batches/${older.batch!.id}/undo`))).toBe('batch_not_latest');

    // The referrer spends the 20 points in the shop.
    await withTransaction((session) => changePoints(session, { userId: referrer.id, delta: -20, reason: 'shop', key: 'test:spent' }));
    expect(errorCode(await admin.post(`/admin/registrations/batches/${newer.batch!.id}/undo`))).toBe('referral_points_spent');
    expect(await User.countDocuments({ _id: newer.approved[0]!.userId })).toBe(1);
    expect((await ApprovalBatch.findById(newer.batch!.id).lean())!.undoneAt).toBeUndefined();
  });
});

describe('roster', () => {
  const csv = (text: string) => Buffer.from(text, 'utf8');

  it('the template is a CSV Excel opens', async () => {
    const res = await admin.get('/admin/roster/template');
    expect(res.status).toBe(200);
    expect(res.headers['content-type']).toMatch(/^text\/csv/);
    expect(res.headers['content-disposition']).toContain('skillhive-roster-template.csv');
    expect(res.text.charCodeAt(0)).toBe(0xfeff);
    expect(res.text).toContain('studentId,fullName,course,yearLevel,college,section,active');
  });

  it('a dry run reports without writing; the import adds, updates, skips bad lines and re-matches waiting sign-ups', async () => {
    await seedRoster([{ studentId: '303000001', fullName: 'Existing Person', course: 'BSIT', yearLevel: 1, college: 'CCS' }]);
    // A sign-up waiting for a student who isn't on the roster yet.
    n += 1;
    const waiting = await submitRegistration(
      t.deps,
      registerSchema.parse({
        studentId: '3030-00002',
        fullName: 'Ana Imported Reyes',
        course: 'BSN',
        yearLevel: '3',
        college: 'CON',
        username: 'ar.waiting',
        password: 'honeybee123',
      }),
      undefined,
    );
    expect((await Registration.findById(waiting.id).lean())!.bestScore).toBe(0);

    const file = csv(
      [
        'Student No,Full Name,Program,Year,College,Section,Status',
        '3030-00001,Existing Person,BSIT,2,CCS,2A,yes', // update: year 1 → 2
        '"3030-00002","Ana Imported Reyes",BSN,3rd year,CON,"3B, evening",yes', // new; a comma inside quotes
        '3030-00003,Second New,BSCS,1,CCS,,', // new, empty status → active
        'bad id!,Someone,BSIT,1,CCS,,yes', // bad ID
        '3030-00004,Al,BSIT,9,CCS,,maybe', // short name, bad year, bad status
        '3030-00003,Duplicate Row,BSCS,1,CCS,,yes', // duplicate ID in the file
        '',
      ].join('\r\n'),
    );

    const dry = await request(t.adminApp)
      .post('/api/v1/admin/roster/import?dryRun=true')
      .set('Authorization', bearer(adminToken))
      .attach('file', file, 'roster.csv');
    expect(dry.status).toBe(200);
    expect(dry.body).toMatchObject({ report: { dryRun: true, rows: 6, created: 2, updated: 1, unchanged: 0, rematched: 0 } });
    expect(await RosterStudent.exists({ studentId: '303000002' })).toBeNull();

    const real = await request(t.adminApp).post('/api/v1/admin/roster/import').set('Authorization', bearer(adminToken)).attach('file', file, 'roster.csv');
    const report = (real.body as { report: { created: number; updated: number; errors: { line: number; message: string }[]; rematched: number } }).report;
    expect(report).toMatchObject({ created: 2, updated: 1 });
    expect(report.errors).toEqual([
      { line: 5, message: 'student ID must be 3 to 20 letters and digits' },
      { line: 6, message: 'name must be 3 to 100 characters; year level must be 1 to 6; active must be yes or no' },
      { line: 7, message: 'student ID already on line 4' },
    ]);
    expect(await RosterStudent.findOne({ studentId: '303000001' }).lean()).toMatchObject({ yearLevel: 2, section: '2A' });
    expect(await RosterStudent.findOne({ studentId: '303000002' }).lean()).toMatchObject({
      fullName: 'Ana Imported Reyes',
      section: '3B, evening',
      yearLevel: 3,
      active: true,
    });
    // The waiting sign-up now has its roster match.
    expect(report.rematched).toBeGreaterThanOrEqual(1);
    expect((await Registration.findById(waiting.id).lean())!.bestScore).toBeGreaterThanOrEqual(85);
    expect(await AuditLog.countDocuments({ action: 'roster.imported' })).toBe(1);

    // The same file again changes nothing.
    const again = await request(t.adminApp).post('/api/v1/admin/roster/import').set('Authorization', bearer(adminToken)).attach('file', file, 'roster.csv');
    expect(again.body).toMatchObject({ report: { created: 0, updated: 0, unchanged: 3 } });
  });

  it('a full term roster can mark everyone missing from it inactive', async () => {
    const file = csv('studentId,fullName\n303000001,Existing Person\n');
    const before = await RosterStudent.countDocuments({ active: true });
    const res = await request(t.adminApp)
      .post('/api/v1/admin/roster/import?deactivateMissing=true')
      .set('Authorization', bearer(adminToken))
      .attach('file', file, 'term.csv');
    expect((res.body as { report: { deactivated: number } }).report.deactivated).toBe(before - 1);
    expect(await RosterStudent.countDocuments({ active: true })).toBe(1);
  });

  it('refuses files without the needed columns, and no file at all', async () => {
    const noId = await request(t.adminApp)
      .post('/api/v1/admin/roster/import')
      .set('Authorization', bearer(adminToken))
      .attach('file', csv('name,course\nSomeone,BSIT\n'), 'x.csv');
    expect(noId.body).toMatchObject({ error: { code: 'csv_missing_columns', details: { missing: ['studentId'] } } });
    expect(errorCode(await request(t.adminApp).post('/api/v1/admin/roster/import').set('Authorization', bearer(adminToken)))).toBe('file_required');
  });

  it('entries can be listed, added and corrected', async () => {
    const created = await admin.post('/admin/roster', { studentId: '4040-0001', fullName: 'Manual Entry', course: 'BSIT', yearLevel: 1 });
    expect(created.status).toBe(201);
    const { entry } = created.body as { entry: { id: string; studentId: string } };
    expect(entry.studentId).toBe('40400001');
    expect(errorCode(await admin.post('/admin/roster', { studentId: '40400001', fullName: 'Same Id Again' }))).toBe('student_id_exists');

    const fixed = await admin.patch(`/admin/roster/${entry.id}`, { fullName: 'Manual Entry Fixed', active: false });
    expect(fixed.body).toMatchObject({ entry: { fullName: 'Manual Entry Fixed', active: false } });
    expect((await RosterStudent.findById(entry.id).lean())!.nameTokens).toEqual(['manual', 'entry', 'fixed']);

    const list = (await admin.get('/admin/roster').query({ q: 'manual entry', active: 'false' })).body as { items: { id: string }[]; total: number };
    expect(list).toMatchObject({ total: 1, items: [{ id: entry.id }] });
  });
});

describe('tutor applications', () => {
  it('pending applications are listed with category names; approve makes a tutor, reject needs a note', async () => {
    const category = await createTestCategory({ name: 'Applications Hive' });
    const application = (headline: string) => ({
      tutorApplication: {
        status: 'pending',
        headline,
        skills: ['Algebra'],
        categories: [category._id],
        about: 'I have tutored algebra for two years at the learning centre.',
        submittedAt: t.clock.now(),
      },
    });
    const yes = await createTestUser(t.deps, { username: 'ar.app.yes', extra: application('Algebra made simple') });
    const no = await createTestUser(t.deps, { username: 'ar.app.no', extra: application('I can teach things') });

    const list = (await admin.get('/admin/tutor-applications')).body as { items: { user: { id: string }; categories: { name: string }[] }[] };
    expect(list.items.map((a) => a.user.id)).toEqual([yes.id, no.id]);
    expect(list.items[0]!.categories).toEqual([{ id: String(category._id), name: 'Applications Hive' }]);

    expect((await admin.post(`/admin/tutor-applications/${yes.id}/approve`)).body).toEqual({ status: 'approved' });
    expect(await User.findById(yes.id).lean()).toMatchObject({ roles: ['learner', 'tutor'], tutorProfile: { headline: 'Algebra made simple' } });
    expect(await Notification.findOne({ user: yes.id, type: 'tutor_application.approved' }).lean()).toBeTruthy();

    expect(errorCode(await admin.post(`/admin/tutor-applications/${no.id}/reject`, {}))).toBe('validation_failed');
    await admin.post(`/admin/tutor-applications/${no.id}/reject`, { note: 'Tell us more about your experience.' }).expect(200);
    expect(await Notification.findOne({ user: no.id, type: 'tutor_application.rejected' }).lean()).toMatchObject({
      body: 'Tell us more about your experience.',
    });
    expect((await admin.post(`/admin/tutor-applications/${no.id}/approve`)).status).toBe(404);
    expect((await admin.get('/admin/tutor-applications')).body).toMatchObject({ items: [] });
  });
});
