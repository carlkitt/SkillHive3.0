import { Types } from 'mongoose';
import request from 'supertest';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { withTransaction } from '../src/db/connect.js';
import { AuditLog } from '../src/models/audit-log.js';
import { HoneyTransaction } from '../src/models/honey-transaction.js';
import { Notification } from '../src/models/notification.js';
import { User } from '../src/models/user.js';
import { markCashoutPaid, rejectCashout } from '../src/modules/wallet/cashouts.service.js';
import { localDate, payoutDateFor } from '../src/modules/wallet/money.js';
import { adjustHoney, adjustHoneySchema, auditLedger, credit, debit, getWallet } from '../src/modules/wallet/wallet.service.js';
import { setupTestApp, type TestHarness } from './helpers/app.js';
import { bearer, createTestTutor, createTestUser, DEFAULT_PASSWORD, loginAs, type ErrorBody } from './helpers/factories.js';

let t: TestHarness;
let maria: string; // tutor
let mariaId: string;
let jorge: string; // tutor without a GCash account
let jorgeId: string;
let learner: string;
let learnerId: string;
let adminId: string;

beforeAll(async () => {
  t = await setupTestApp();
  mariaId = (await createTestTutor(t.deps, { username: 'c.maria', fullName: 'Maria Santos' })).id;
  jorgeId = (await createTestTutor(t.deps, { username: 'c.jorge', fullName: 'Jorge Mirano' })).id;
  learnerId = (await createTestUser(t.deps, { username: 'c.learner' })).id;
  adminId = (await createTestUser(t.deps, { username: 'c.admin', roles: ['admin'] })).id;
  await login();
});

afterAll(async () => {
  await t.close();
});

async function login() {
  maria = (await loginAs(t.app, 'c.maria')).accessToken;
  jorge = (await loginAs(t.app, 'c.jorge')).accessToken;
  learner = (await loginAs(t.app, 'c.learner')).accessToken;
}

const as = (token: string) => ({
  get: (path: string) => request(t.app).get(`/api/v1${path}`).set('Authorization', bearer(token)),
  post: (path: string, body: object = {}) => request(t.app).post(`/api/v1${path}`).set('Authorization', bearer(token)).send(body),
  put: (path: string, body: object = {}) => request(t.app).put(`/api/v1${path}`).set('Authorization', bearer(token)).send(body),
});
const errorCode = (res: request.Response) => (res.body as ErrorBody).error.code;

let keyCounter = 0;
/** Gives a user Honey: earned (tutoring income, cashable) or topped up. */
function give(userId: string, honey: number, earned: boolean) {
  keyCounter += 1;
  return withTransaction((session) =>
    credit(session, { userId, type: earned ? 'earning' : 'topup', key: `test:${keyCounter}` }, honey, { cashable: earned }),
  );
}
function spend(userId: string, honey: number) {
  keyCounter += 1;
  return withTransaction((session) => debit(session, { userId, type: 'booking_payment', key: `test:${keyCounter}` }, honey));
}

interface CashoutBody {
  cashout: { id: string; honey: number; pesos: number; payoutDate: string; status: string; gcash: { number: string; name: string } };
}

describe('wallet rules', () => {
  it('spending uses Honey that wasn’t earned first; earned Honey stays cashable longest', async () => {
    const userId = (await createTestTutor(t.deps, { username: 'c.rules' })).id;
    await give(userId, 150, false); // topped up
    await give(userId, 150, true); // earned
    expect(await getWallet(userId)).toEqual({ balance: 300, cashable: 150, cashoutHeld: 0 });

    expect(await spend(userId, 100)).toEqual({ balance: 200, cashable: 150, cashoutHeld: 0 });
    expect(await spend(userId, 100)).toEqual({ balance: 100, cashable: 100, cashoutHeld: 0 });
    const short = await spend(userId, 101).catch((e: unknown) => e);
    expect(short).toMatchObject({ status: 402, code: 'not_enough_honey', message: 'You need 1 more Honey.', details: { need: 1, balance: 100 } });
    expect(await getWallet(userId)).toEqual({ balance: 100, cashable: 100, cashoutHeld: 0 });

    const lines = await HoneyTransaction.find({ user: userId }).sort({ createdAt: 1, _id: 1 }).lean();
    expect(lines.map((l) => [l.type, l.amount, l.cashableDelta, l.balanceAfter, l.cashableAfter])).toEqual([
      ['topup', 150, 0, 150, 0],
      ['earning', 150, 150, 300, 150],
      ['booking_payment', -100, 0, 200, 150],
      ['booking_payment', -100, -50, 100, 100],
    ]);
  });

  it('the same event never applies twice', async () => {
    const userId = (await createTestUser(t.deps, { username: 'c.idem' })).id;
    const once = () => withTransaction((session) => credit(session, { userId, type: 'topup', key: 'topup:TU-20261207-SAME01' }, 19));
    await once();
    await expect(once()).rejects.toMatchObject({ code: 'already_applied' });
    expect(await getWallet(userId)).toMatchObject({ balance: 19 });
  });
});

describe('cash-out account', () => {
  it('is for tutors only', async () => {
    expect((await as(learner).get('/cashouts/account')).status).toBe(403);
    expect((await as(learner).post('/cashouts', { honey: 100 })).status).toBe(403);
    expect((await as(learner).get('/tutor/summary')).status).toBe(403);
  });

  it('starts empty and shows the rules', async () => {
    const res = await as(maria).get('/cashouts/account');
    expect(res.body).toEqual({
      gcash: null,
      rules: {
        minHoney: 100,
        pesosPerHoney: 1,
        saturdayCutoff: '23:59',
        timezone: 'Asia/Manila',
        payoutDateIfRequestedNow: payoutDateFor(t.clock.now(), 'Asia/Manila', '23:59'),
      },
    });
  });

  it('changing it needs the password; numbers are stored in one form', async () => {
    const body = { number: '+63 917 555 0142', name: 'Maria Santos' };
    expect(errorCode(await as(maria).put('/cashouts/account', body))).toBe('validation_failed');
    expect(errorCode(await as(maria).put('/cashouts/account', { ...body, password: 'not-my-password' }))).toBe('wrong_password');
    expect(errorCode(await as(maria).put('/cashouts/account', { ...body, number: '12345', password: DEFAULT_PASSWORD }))).toBe(
      'validation_failed',
    );

    const res = await as(maria).put('/cashouts/account', { ...body, password: DEFAULT_PASSWORD });
    expect(res.status).toBe(200);
    expect(res.body).toMatchObject({ gcash: { number: '09175550142', name: 'Maria Santos' } });
    const audit = await AuditLog.findOne({ action: 'cashout.account_changed', actor: mariaId }).lean();
    expect(audit?.details).toEqual({ numberEndsWith: '0142', name: 'Maria Santos' });
  });
});

describe('cash-out requests', () => {
  it('refuses less than 100 Honey, and tutors without a GCash account', async () => {
    const low = await as(maria).post('/cashouts', { honey: 99 });
    expect(low.status).toBe(400);
    expect((low.body as ErrorBody).error).toMatchObject({ code: 'cashout_below_minimum', message: 'Cash out at least 100 Honey.' });

    await give(jorgeId, 200, true);
    expect(errorCode(await as(jorge).post('/cashouts', { honey: 100 }))).toBe('gcash_account_missing');
    expect(await getWallet(jorgeId)).toMatchObject({ balance: 200, cashable: 200, cashoutHeld: 0 });
  });

  it('only earned Honey can be cashed out, and it is held at once', async () => {
    await give(mariaId, 150, false);
    await give(mariaId, 150, true);
    const tooMuch = await as(maria).post('/cashouts', { honey: 200 });
    expect(tooMuch.status).toBe(402);
    expect((tooMuch.body as ErrorBody).error).toMatchObject({ code: 'not_enough_cashable', message: 'You can cash out up to 150 Honey.' });

    const res = await as(maria).post('/cashouts', { honey: 150 });
    expect(res.status).toBe(201);
    expect(res.body).toMatchObject({
      cashout: {
        honey: 150,
        pesos: 150,
        status: 'requested',
        gcash: { number: '09175550142', name: 'Maria Santos' },
        payoutDate: payoutDateFor(t.clock.now(), 'Asia/Manila', '23:59'),
      },
    });
    expect(await getWallet(mariaId)).toEqual({ balance: 150, cashable: 0, cashoutHeld: 150 });

    // A later account change doesn't redirect a payout already requested.
    await as(maria).put('/cashouts/account', { number: '09998887777', name: 'Someone Else', password: DEFAULT_PASSWORD });
    const list = await as(maria).get('/cashouts');
    expect(list.body).toMatchObject({ items: [{ gcash: { number: '09175550142' } }], hasMore: false });
    await as(maria).put('/cashouts/account', { number: '09175550142', name: 'Maria Santos', password: DEFAULT_PASSWORD });
  });

  it('simultaneous requests can’t take more than the tutor earned', async () => {
    const tutor = await createTestTutor(t.deps, {
      username: 'c.rush',
      extra: { tutorProfile: { gcash: { number: '09170000001', name: 'Rush Tutor' } } },
    });
    const token = (await loginAs(t.app, tutor.username)).accessToken;
    await give(tutor.id, 250, true);
    const results = await Promise.all(Array.from({ length: 5 }, () => as(token).post('/cashouts', { honey: 100 })));
    expect(results.filter((r) => r.status === 201)).toHaveLength(2);
    expect(results.filter((r) => r.status !== 201).every((r) => errorCode(r) === 'not_enough_cashable')).toBe(true);
    expect(await getWallet(tutor.id)).toEqual({ balance: 50, cashable: 50, cashoutHeld: 200 });
  });

  it('shows on the tutor home', async () => {
    const res = await as(maria).get('/tutor/summary');
    expect(res.status).toBe(200);
    expect(res.body).toMatchObject({
      wallet: { balance: 150, cashable: 0, cashoutHeld: 150 },
      incomingHoney: 0,
      nextPayout: { date: payoutDateFor(t.clock.now(), 'Asia/Manila', '23:59'), honey: 150, pesos: 150 },
      pendingCashouts: { count: 1, honey: 150 },
      cashout: { minHoney: 100, canRequest: false },
    });
  });
});

describe('paying out and rejecting (admin service)', () => {
  it('rejecting returns the Honey, still cashable', async () => {
    await give(mariaId, 120, true);
    const res = await as(maria).post('/cashouts', { honey: 120 });
    const { id } = (res.body as CashoutBody).cashout;
    const before = await getWallet(mariaId);

    const rejected = await rejectCashout(t.deps, adminId, new Types.ObjectId(id), { reason: 'GCash name does not match' });
    expect(rejected).toMatchObject({ status: 'rejected', rejectReason: 'GCash name does not match' });
    expect(await getWallet(mariaId)).toEqual({
      balance: before.balance + 120,
      cashable: before.cashable + 120,
      cashoutHeld: before.cashoutHeld - 120,
    });
    const line = await HoneyTransaction.findOne({ idempotencyKey: `cashout:${id}:returned` }).lean();
    expect(line).toMatchObject({ type: 'cashout_returned', amount: 120, cashableDelta: 120, heldDelta: -120 });
    expect(await Notification.findOne({ user: mariaId, type: 'cashout.rejected' }).lean()).toMatchObject({
      body: 'Your 120 Honey cash-out was turned down: GCash name does not match. The Honey is back in your wallet.',
    });

    await expect(rejectCashout(t.deps, adminId, new Types.ObjectId(id), { reason: 'again, twice' })).rejects.toMatchObject({
      code: 'cashout_closed',
    });
    expect(await AuditLog.countDocuments({ action: 'cashout.rejected', 'target.id': new Types.ObjectId(id) })).toBe(1);
  });

  it('is marked paid from the payout date on; the held Honey leaves', async () => {
    const open = (await as(maria).get('/cashouts')).body as { items: { id: string; status: string; payoutDate: string }[] };
    const pending = open.items.find((c) => c.status === 'requested')!;
    const id = new Types.ObjectId(pending.id);

    if (localDate(t.clock.now(), 'Asia/Manila') < pending.payoutDate) {
      await expect(markCashoutPaid(t.deps, adminId, id, { gcashReference: '1234567890' })).rejects.toMatchObject({
        code: 'before_payout_date',
      });
    }
    t.clock.advanceDays(8);
    await login();
    const before = await getWallet(mariaId);
    const paid = await markCashoutPaid(t.deps, adminId, id, { gcashReference: '1234567890' });
    expect(paid).toMatchObject({ status: 'paid', gcashReference: '1234567890' });
    expect(await getWallet(mariaId)).toEqual({ ...before, cashoutHeld: before.cashoutHeld - 150 });
    expect(await HoneyTransaction.findOne({ idempotencyKey: `cashout:${pending.id}:paid` }).lean()).toMatchObject({
      type: 'cashout_paid',
      amount: 0,
      heldDelta: -150,
    });
    await expect(markCashoutPaid(t.deps, adminId, id, { gcashReference: '1234567890' })).rejects.toMatchObject({ code: 'cashout_closed' });
    const sentNote = await Notification.findOne({ user: mariaId, type: 'cashout.paid' }).lean();
    expect(sentNote).toMatchObject({ title: 'Cash-out sent', data: { cashoutId: pending.id } });
    expect(sentNote!.body).toMatch(/^₱[\d,.]+ was sent to your GCash \(reference 1234567890\)\.$/);

    const summary = await as(maria).get('/tutor/summary');
    expect(summary.body).toMatchObject({ nextPayout: null, pendingCashouts: { count: 0, honey: 0 } });
  });
});

describe('admin adjustments and the ledger audit', () => {
  it('an adjustment needs a reason, can’t go below zero, and is audited', async () => {
    expect(adjustHoneySchema.safeParse({ userId: learnerId, honey: 50, reason: '' }).success).toBe(false);
    expect(adjustHoneySchema.safeParse({ userId: learnerId, honey: 0, reason: 'Nothing at all' }).success).toBe(false);

    const added = await adjustHoney(t.deps, adminId, adjustHoneySchema.parse({ userId: learnerId, honey: 50, reason: 'GCash paid twice, refund' }));
    expect(added).toEqual({ balance: 50, cashable: 0, cashoutHeld: 0 });
    await expect(
      adjustHoney(t.deps, adminId, adjustHoneySchema.parse({ userId: learnerId, honey: -60, reason: 'Too much taken back' })),
    ).rejects.toMatchObject({ code: 'not_enough_honey' });
    expect(await adjustHoney(t.deps, adminId, adjustHoneySchema.parse({ userId: learnerId, honey: -20, reason: 'Partial correction' }))).toEqual({
      balance: 30,
      cashable: 0,
      cashoutHeld: 0,
    });

    const audit = await AuditLog.find({ action: 'wallet.adjusted', 'target.id': learnerId }).sort({ createdAt: 1 }).lean();
    expect(audit.map((a) => (a.details as { honey: number }).honey)).toEqual([50, -20]);
    const lines = await HoneyTransaction.find({ user: learnerId, type: 'admin_adjust' }).sort({ createdAt: 1, _id: 1 }).lean();
    expect(lines.map((l) => [l.amount, l.note, String(l.admin)])).toEqual([
      [50, 'GCash paid twice, refund', adminId],
      [-20, 'Partial correction', adminId],
    ]);
  });

  it('every wallet matches its ledger; a balance changed behind its back is flagged', async () => {
    expect((await auditLedger()).drift).toEqual([]);

    await User.updateOne({ _id: learnerId }, { $inc: { 'wallet.balance': 500 } });
    const { drift, checkedUsers } = await auditLedger();
    expect(checkedUsers).toBeGreaterThan(3);
    expect(drift).toEqual([
      { userId: learnerId, wallet: { balance: 530, cashable: 0, cashoutHeld: 0 }, ledger: { balance: 30, cashable: 0, cashoutHeld: 0 } },
    ]);
    await User.updateOne({ _id: learnerId }, { $inc: { 'wallet.balance': -500 } });
  });
});
