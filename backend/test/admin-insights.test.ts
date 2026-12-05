import { Types } from 'mongoose';
import request from 'supertest';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { AuditLog } from '../src/models/audit-log.js';
import { Booking } from '../src/models/booking.js';
import { Cashout } from '../src/models/cashout.js';
import { Payment } from '../src/models/payment.js';
import { Registration } from '../src/models/registration.js';
import { Slot } from '../src/models/slot.js';
import { TutoringSession } from '../src/models/tutoring-session.js';
import { renderTablePdf } from '../src/modules/admin/pdf.js';
import { localDate } from '../src/modules/wallet/money.js';
import { setupTestApp, type TestHarness } from './helpers/app.js';
import { bearer, createTestCategory, createTestTutor, createTestUser, loginAs, type ErrorBody } from './helpers/factories.js';

let t: TestHarness;
let adminToken: string;
let today: string;

beforeAll(async () => {
  t = await setupTestApp();
  await createTestUser(t.deps, { username: 'ai.admin', roles: ['admin'] });
  adminToken = (await loginAs(t.adminApp, 'ai.admin')).accessToken;
  today = localDate(t.clock.now(), 'Asia/Manila');
  await seed();
});

afterAll(async () => {
  await t.close();
});

const admin = { get: (p: string) => request(t.adminApp).get(`/api/v1${p}`).set('Authorization', bearer(adminToken)) };
const errorCode = (res: request.Response) => (res.body as ErrorBody).error.code;

/** One of everything today: a sign-up, a paid top-up, a booking for a completed session, a paid cash-out. */
async function seed() {
  const now = t.clock.now();
  const learner = await createTestUser(t.deps, { username: 'ai.learner', fullName: '=HYPERLINK("evil")' });
  const tutor = await createTestTutor(t.deps, { username: 'ai.tutor', fullName: 'Tina Tutor' });
  const category = await createTestCategory({ name: 'Insights Hive' });
  const [session] = await TutoringSession.create([{ tutor: tutor.user._id, category: category._id, title: 'Statistics 101', priceHoney: 50 }]);
  const startsAt = new Date(now.getTime() - 2 * 60 * 60_000);
  const endsAt = new Date(now.getTime() - 60 * 60_000);
  const [slot] = await Slot.create([
    { session: session!._id, tutor: tutor.user._id, startsAt, endsAt, mode: 'online', capacity: 2, bookedCount: 1, status: 'completed', endedAt: now },
  ]);
  await Booking.create([
    {
      learner: learner.user._id,
      slot: slot!._id,
      session: session!._id,
      tutor: tutor.user._id,
      startsAt,
      endsAt,
      status: 'completed',
      escrow: 'released',
      priceHoney: 50,
      discountHoney: 5,
      paidHoney: 45,
      completedAt: now,
    },
  ]);
  await Payment.create([
    {
      user: learner.user._id,
      reference: 'TU-20261205-INSGT1',
      pesoCentavos: 10_000,
      honey: 95,
      status: 'honey_added',
      expiresAt: now,
      honeyAddedAt: now,
    },
  ]);
  await Cashout.create([
    {
      tutor: tutor.user._id,
      honey: 100,
      pesoCentavos: 10_000,
      gcash: { number: '09175550142', name: 'Tina Tutor' },
      payoutDate: today,
      status: 'paid',
      gcashReference: '7001234567',
      paidAt: now,
    },
  ]);
  await Registration.create([
    { studentId: '202599999', fullName: 'Waiting Student', username: 'ai.waiting', passwordHash: 'x', bestScore: 90, status: 'pending' },
  ]);
}

describe('dashboard', () => {
  it('counts what needs attention and today at a glance', async () => {
    const res = await admin.get('/admin/dashboard');
    expect(res.status).toBe(200);
    expect(res.body).toMatchObject({
      attention: { pendingRegistrations: 1, strongMatches: 1, pendingTutorApplications: 0, cashoutsDue: 0, unreadSupport: 0 },
      users: { active: 2, tutors: 1, learnersOnly: 1, deactivated: 0 },
      today: { date: today, bookings: 1, completedSessions: 1, topups: 1, topupPesos: 100 },
      live: { sessions: 0 },
    });
  });
});

describe('analytics', () => {
  it('gives every day of the range and totals that agree with the records', async () => {
    const res = await admin.get('/admin/analytics').query({ from: today, to: today });
    expect(res.status).toBe(200);
    expect(res.body).toMatchObject({
      range: { from: today, to: today, days: 1 },
      totals: {
        newUsers: 2,
        bookings: 1,
        bookingHoney: 45,
        completedSessions: 1,
        topups: 1,
        topupPesos: 100,
        honeyIssued: 95,
        cashoutsPaid: 1,
        cashoutPesos: 100,
        voucherHoney: 5,
        tutorEarnings: 50,
      },
      daily: [{ date: today, newUsers: 2, bookings: 1, completedSessions: 1, topupPesos: 100, honeyIssued: 95, cashoutPesos: 100 }],
      topTutors: [{ fullName: 'Tina Tutor', sessions: 1, learners: 1, honeyEarned: 50 }],
      topCategories: [{ name: 'Insights Hive', bookings: 1, honey: 45 }],
      topSessions: [{ title: 'Statistics 101', bookings: 1 }],
    });
    const month = (await admin.get('/admin/analytics')).body as { range: { days: number }; daily: unknown[] };
    expect(month.range.days).toBe(30);
    expect(month.daily).toHaveLength(30);
  });

  it('checks the range', async () => {
    expect(errorCode(await admin.get('/admin/analytics').query({ from: '2026-12-10', to: '2026-12-01' }))).toBe('invalid_range');
    expect(errorCode(await admin.get('/admin/analytics').query({ from: '2025-01-01', to: '2026-12-01' }))).toBe('range_too_long');
    expect(errorCode(await admin.get('/admin/analytics').query({ from: '2026-02-30' }))).toBe('validation_failed');
  });
});

describe('reports', () => {
  it('CSV: opens in Excel, has the rows and totals, and neutralises formulas in names', async () => {
    const topups = await admin.get('/admin/reports/topups').query({ from: today, to: today });
    expect(topups.status).toBe(200);
    expect(topups.headers['content-type']).toMatch(/^text\/csv/);
    expect(topups.headers['content-disposition']).toContain(`skillhive-topups-${today}-to-${today}.csv`);
    expect(topups.headers['x-report-rows']).toBe('1');
    expect(topups.text.charCodeAt(0)).toBe(0xfeff);
    const lines = topups.text.slice(1).trim().split('\r\n');
    expect(lines[0]).toBe('Started,Reference,Student,Username,Pesos,Honey,Status,Honey added');
    expect(lines[1]).toContain('TU-20261205-INSGT1');
    expect(lines[1]).toContain(`"'=HYPERLINK(""evil"")"`);
    expect(lines[1]).toContain(',100.00,95,honey_added,');
    expect(lines[2]).toBe('Total: 1 paid of 1,,,,100.00,95,,');

    for (const kind of ['summary', 'cashouts', 'bookings', 'honey-ledger', 'users']) {
      const res = await admin.get(`/admin/reports/${kind}`).query({ from: today, to: today });
      expect(res.status, kind).toBe(200);
    }
    const summary = await admin.get('/admin/reports/summary').query({ from: today, to: today });
    expect(summary.text).toContain('Pesos received from top-ups,₱100.00');
    expect(summary.text).toContain('Honey SkillHive paid for vouchers,5');
  });

  it('PDF: a real PDF, and every export is audited', async () => {
    const res = await admin.get('/admin/reports/cashouts').query({ from: today, to: today, format: 'pdf' }).buffer(true).parse((r, done) => {
      const chunks: Buffer[] = [];
      r.on('data', (c: Buffer) => chunks.push(c));
      r.on('end', () => done(null, Buffer.concat(chunks)));
    });
    expect(res.status).toBe(200);
    expect(res.headers['content-type']).toBe('application/pdf');
    expect((res.body as Buffer).subarray(0, 5).toString()).toBe('%PDF-');
    expect(await AuditLog.countDocuments({ action: 'report.exported', 'details.format': 'pdf', 'details.kind': 'cashouts' })).toBe(1);

    expect((await admin.get('/admin/reports/passwords')).status).toBe(404);
    expect(errorCode(await admin.get('/admin/reports/topups').query({ format: 'xlsx' }))).toBe('validation_failed');
  });

  it('long tables continue on new pages with the header repeated', async () => {
    const rows = Array.from({ length: 120 }, (_, i) => [`Row ${i + 1}`, 'A rather long name that will not fit in its column at all', String(i)]);
    const pdf = await renderTablePdf({
      title: 'Test',
      subtitle: 'Many rows',
      columns: [
        { label: 'Row', weight: 1 },
        { label: 'Name', weight: 1 },
        { label: 'N', weight: 1, align: 'right' },
      ],
      rows,
      totals: ['Total', '', '120'],
      note: 'A note under the table.',
    });
    const pages = pdf.toString('latin1').match(/\/Type \/Page[^s]/g) ?? [];
    expect(pages.length).toBeGreaterThanOrEqual(3);
  });
});

describe('audit trail', () => {
  it('lists admin actions newest first, filtered by action prefix and target', async () => {
    const res = await admin.get('/admin/audit-logs').query({ action: 'report.' });
    const body = res.body as { items: { action: string; actor: { username: string } }[] };
    expect(body.items.length).toBeGreaterThanOrEqual(2);
    expect(body.items.every((i) => i.action === 'report.exported')).toBe(true);
    expect(body.items[0]!.actor).toMatchObject({ username: 'ai.admin' });
    const none = (await admin.get('/admin/audit-logs').query({ targetId: String(new Types.ObjectId()) })).body as { items: unknown[] };
    expect(none.items).toEqual([]);
  });
});
