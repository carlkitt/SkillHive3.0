import { readdir } from 'node:fs/promises';
import path from 'node:path';
import request from 'supertest';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { withTransaction } from '../src/db/connect.js';
import { JOBS } from '../src/jobs/scheduler.js';
import { AuditLog } from '../src/models/audit-log.js';
import { Cashout } from '../src/models/cashout.js';
import { Notification } from '../src/models/notification.js';
import { sendCashoutSummary } from '../src/modules/wallet/admin-money.service.js';
import { localDate } from '../src/modules/wallet/money.js';
import { credit, getWallet } from '../src/modules/wallet/wallet.service.js';
import { setupTestApp, type TestHarness } from './helpers/app.js';
import { bearer, createTestTutor, createTestUser, loginAs, testImage, type ErrorBody } from './helpers/factories.js';
import { FakePaymongo } from './helpers/fake-paymongo.js';

let t: TestHarness;
const paymongo = new FakePaymongo();
let adminToken: string;
let adminId: string;
let maria: { id: string; token: string };
let jorge: { id: string; token: string };

const DAY = 24 * 60 * 60_000;

beforeAll(async () => {
  t = await setupTestApp({}, undefined, { paymongo });
  adminId = (await createTestUser(t.deps, { username: 'am.admin', roles: ['admin'] })).id;
  await createTestUser(t.deps, { username: 'am.admin.off', roles: ['admin'], status: 'deactivated' });
  const gcash = (name: string) => ({ tutorProfile: { gcash: { number: '09175550142', name } } });
  maria = { id: (await createTestTutor(t.deps, { username: 'am.maria', fullName: 'Maria Santos', extra: gcash('Maria Santos') })).id, token: '' };
  jorge = { id: (await createTestTutor(t.deps, { username: 'am.jorge', fullName: 'Jorge Mirano', extra: gcash('Jorge Mirano') })).id, token: '' };
  await login();
});

afterAll(async () => {
  await t.close();
});

async function login() {
  adminToken = (await loginAs(t.adminApp, 'am.admin')).accessToken;
  maria.token = (await loginAs(t.app, 'am.maria')).accessToken;
  jorge.token = (await loginAs(t.app, 'am.jorge')).accessToken;
}

const admin = {
  get: (p: string) => request(t.adminApp).get(`/api/v1${p}`).set('Authorization', bearer(adminToken)),
  post: (p: string, body: object = {}) => request(t.adminApp).post(`/api/v1${p}`).set('Authorization', bearer(adminToken)).send(body),
};
const as = (token: string) => ({
  get: (p: string) => request(t.app).get(`/api/v1${p}`).set('Authorization', bearer(token)),
  post: (p: string, body: object = {}) => request(t.app).post(`/api/v1${p}`).set('Authorization', bearer(token)).send(body),
});
const errorCode = (res: request.Response) => (res.body as ErrorBody).error.code;

let keys = 0;
function earn(userId: string, honey: number) {
  keys += 1;
  return withTransaction((session) => credit(session, { userId, type: 'earning', key: `test:earn:${keys}` }, honey, { cashable: true }));
}

async function requestCashout(tutor: { id: string; token: string }, honey: number) {
  await earn(tutor.id, honey);
  const res = await as(tutor.token).post('/cashouts', { honey });
  expect(res.status, JSON.stringify(res.body)).toBe(201);
  return (res.body as { cashout: { id: string; payoutDate: string } }).cashout;
}

/** Moves the clock to the cash-out's payout date (Manila), plus `extraDays`. */
async function goTo(payoutDate: string, extraDays = 0) {
  while (localDate(t.clock.now(), 'Asia/Manila') < payoutDate) t.clock.advance(DAY);
  t.clock.advance(extraDays * DAY);
  await login();
}

interface AdminCashout {
  id: string;
  status: string;
  due: boolean;
  overdue: boolean;
  tutor: { id: string; fullName: string };
  gcash: { number: string };
  gcashReference?: string;
  receiptUrl: string | null;
}

describe('cash-outs', () => {
  let first: { id: string; payoutDate: string };

  it('a new request alerts every active admin', async () => {
    first = await requestCashout(maria, 150);
    const note = await Notification.findOne({ user: adminId, type: 'cashout.requested' }).lean();
    expect(note).toMatchObject({ title: 'New cash-out request', data: { cashoutId: first.id } });
    expect(note!.body).toBe(`Maria Santos asked for ₱150.00 (150 Honey), paid ${first.payoutDate}.`);
    expect(await Notification.countDocuments({ type: 'cashout.requested' })).toBe(1); // not the deactivated admin
  });

  it('the list shows the tutor and the full GCash details; due and overdue follow the payout date', async () => {
    const before = (await admin.get('/admin/cashouts')).body as { items: AdminCashout[] };
    const row = before.items.find((c) => c.id === first.id)!;
    expect(row).toMatchObject({ status: 'requested', tutor: { id: maria.id, fullName: 'Maria Santos' }, gcash: { number: '09175550142' } });
    if (localDate(t.clock.now(), 'Asia/Manila') < first.payoutDate) {
      expect(row).toMatchObject({ due: false, overdue: false });
      expect(errorCode(await request(t.adminApp)
        .post(`/api/v1/admin/cashouts/${first.id}/mark-paid`)
        .set('Authorization', bearer(adminToken))
        .field('gcashReference', '5001234567')
        .attach('receipt', await testImage(), 'receipt.png'))).toBe('before_payout_date');
      // The receipt of a refused payment isn't kept.
      const receipts = await readdir(path.join(t.uploadsDir, 'receipts')).catch(() => []);
      expect(receipts).toEqual([]);
    }

    await goTo(first.payoutDate);
    const due = (await admin.get('/admin/cashouts').query({ when: 'due' })).body as { items: AdminCashout[] };
    expect(due.items.find((c) => c.id === first.id)).toMatchObject({ due: true, overdue: false });

    const summary = (await admin.get('/admin/cashouts/summary')).body as { due: { count: number; pesos: number }; byPayoutDate: unknown[] };
    expect(summary).toMatchObject({ due: { count: 1, honey: 150, pesos: 150 }, overdue: { count: 0 } });
    expect(summary.byPayoutDate).toEqual([{ payoutDate: first.payoutDate, count: 1, honey: 150, pesos: 150 }]);
  });

  it('mark paid stores the GCash reference and the receipt, and tells the tutor (exit check)', async () => {
    expect(errorCode(await request(t.adminApp)
      .post(`/api/v1/admin/cashouts/${first.id}/mark-paid`)
      .set('Authorization', bearer(adminToken))
      .field('gcashReference', '12'))).toBe('validation_failed');
    expect(errorCode(await request(t.adminApp)
      .post(`/api/v1/admin/cashouts/${first.id}/mark-paid`)
      .set('Authorization', bearer(adminToken))
      .field('gcashReference', '5001234567')
      .attach('receipt', Buffer.from('not an image'), 'receipt.png'))).toBe('invalid_image');

    const res = await request(t.adminApp)
      .post(`/api/v1/admin/cashouts/${first.id}/mark-paid`)
      .set('Authorization', bearer(adminToken))
      .field('gcashReference', '5001234567')
      .attach('receipt', await testImage('jpeg'), 'receipt.jpg');
    expect(res.status, JSON.stringify(res.body)).toBe(200);
    const paid = (res.body as { cashout: AdminCashout }).cashout;
    expect(paid).toMatchObject({ status: 'paid', gcashReference: '5001234567', due: false });
    expect(paid.receiptUrl).toMatch(/^\/api\/v1\/files\/receipts\/[A-Za-z0-9_-]{22}\.webp$/);

    const stored = await Cashout.findById(first.id).lean();
    expect(stored).toMatchObject({ status: 'paid', gcashReference: '5001234567', paidBy: expect.anything() as unknown });
    expect(stored!.receiptPath).toMatch(/^receipts\//);
    expect(await getWallet(maria.id)).toMatchObject({ cashoutHeld: 0 });

    const note = await Notification.findOne({ user: maria.id, type: 'cashout.paid' }).lean();
    expect(note).toMatchObject({ title: 'Cash-out sent', body: '₱150.00 was sent to your GCash (reference 5001234567).', data: { cashoutId: first.id } });
    expect(await AuditLog.findOne({ action: 'cashout.paid', 'target.id': stored!._id }).lean()).toMatchObject({
      details: { gcashReference: '5001234567' },
      ip: expect.any(String) as string,
    });

    // The admin opens the receipt on the admin listener…
    const adminView = await request(t.adminApp).get(paid.receiptUrl!).set('Authorization', bearer(adminToken));
    expect(adminView.status).toBe(200);
    expect(adminView.headers['content-type']).toBe('image/webp');
    expect((await request(t.app).get(paid.receiptUrl!).set('Authorization', bearer(maria.token))).status).toBe(404);
    // …and the tutor sees their own copy through their cash-out.
    const mine = (await as(maria.token).get('/cashouts')).body as { items: { id: string; receiptUrl: string | null }[] };
    const url = mine.items.find((c) => c.id === first.id)!.receiptUrl!;
    expect(url).toBe(`/api/v1/cashouts/${first.id}/receipt`);
    const tutorView = await as(maria.token).get(url.replace('/api/v1', ''));
    expect(tutorView.status).toBe(200);
    expect(tutorView.headers['content-type']).toBe('image/webp');
    expect((await as(jorge.token).get(url.replace('/api/v1', ''))).status).toBe(404);

    expect(errorCode(await request(t.adminApp)
      .post(`/api/v1/admin/cashouts/${first.id}/mark-paid`)
      .set('Authorization', bearer(adminToken))
      .field('gcashReference', '5001234567'))).toBe('cashout_closed');
  });

  it('reject sends the Honey back and is listed with the reason', async () => {
    const c = await requestCashout(jorge, 200);
    expect(errorCode(await admin.post(`/admin/cashouts/${c.id}/reject`, { reason: 'no' }))).toBe('validation_failed');
    const res = await admin.post(`/admin/cashouts/${c.id}/reject`, { reason: 'The GCash name does not match.' });
    expect(res.body).toMatchObject({ cashout: { status: 'rejected', rejectReason: 'The GCash name does not match.', tutor: { id: jorge.id } } });
    expect(await getWallet(jorge.id)).toMatchObject({ balance: 200, cashable: 200, cashoutHeld: 0 });
    const closed = (await admin.get('/admin/cashouts').query({ status: 'rejected' })).body as { items: AdminCashout[] };
    expect(closed.items.map((x) => x.id)).toEqual([c.id]);
    expect((await admin.get('/admin/cashouts/0123456789abcdef01234567')).status).toBe(404);
  });

  it('on payout day every admin is told what to send, once', async () => {
    const c = await requestCashout(maria, 120);
    await goTo(c.payoutDate, 1); // one day late: overdue
    const sent = await sendCashoutSummary(t.deps);
    expect(sent).toMatchObject({ sent: true, due: { count: 1, pesos: 120 }, overdue: { count: 1 } });
    const note = await Notification.findOne({ user: adminId, type: 'cashout.summary' }).lean();
    expect(note).toMatchObject({ title: 'Payout day: 1 cash-out, ₱120.00', body: 'Send today: Maria Santos ₱120.00. 1 of them are overdue.' });
    expect((await sendCashoutSummary(t.deps)).sent).toBe(false);
    expect(await Notification.countDocuments({ type: 'cashout.summary' })).toBe(1);

    const overdue = (await admin.get('/admin/cashouts').query({ when: 'overdue' })).body as { items: AdminCashout[] };
    expect(overdue.items.map((x) => x.id)).toEqual([c.id]);
  });

  it('the summary job runs on Sundays from 07:00 Manila only', () => {
    const job = JOBS.find((j) => j.name === 'cashout-summary')!;
    const at = (iso: string) => new Date(iso);
    expect(job.due(at('2026-12-05T23:30:00Z'), null, t.deps)).toBe(true); // Sun 07:30
    expect(job.due(at('2026-12-05T22:30:00Z'), null, t.deps)).toBe(false); // Sun 06:30
    expect(job.due(at('2026-12-04T23:30:00Z'), null, t.deps)).toBe(false); // Sat 07:30
    expect(job.due(at('2026-12-06T02:00:00Z'), at('2026-12-05T23:30:00Z'), t.deps)).toBe(false); // already ran today
  });
});

describe('top-ups', () => {
  let learner: { id: string; token: string };

  beforeAll(async () => {
    learner = { id: (await createTestUser(t.deps, { username: 'am.ana', fullName: 'Ana Reyes' })).id, token: '' };
    learner.token = (await loginAs(t.app, 'am.ana')).accessToken;
  });

  it('lists top-ups with the student and PayMongo IDs, by reference, name or status', async () => {
    const res = await as(learner.token).post('/wallet/topups', { pesos: 100 });
    const { reference } = (res.body as { topup: { reference: string } }).topup;

    const list = (await admin.get('/admin/topups').query({ q: 'ana reyes' })).body as {
      items: { reference: string; user: { id: string }; paymongo: { intentId: string }; checkoutUrl?: string }[];
      totals: { count: number; pesos: number };
    };
    expect(list.items).toHaveLength(1);
    expect(list.items[0]).toMatchObject({ reference, user: { id: learner.id }, paymongo: { intentId: expect.stringMatching(/^pi_test_/) as string } });
    expect(list.items[0]!.checkoutUrl).toBeUndefined();
    expect(list.totals).toMatchObject({ count: 1, pesos: 100 });
    expect(((await admin.get('/admin/topups').query({ q: reference.toLowerCase() })).body as { items: unknown[] }).items).toHaveLength(1);
    expect(((await admin.get('/admin/topups').query({ status: 'honey_added' })).body as { items: unknown[] }).items).toHaveLength(0);
    expect((await admin.get(`/admin/topups/${reference}`)).body).toMatchObject({ topup: { reference, status: 'awaiting_gcash' } });
    expect((await admin.get('/admin/topups/TU-20990101-NOPE00')).status).toBe(404);
  });

  it('“Check with PayMongo” settles a paid top-up once, and is audited', async () => {
    const res = await as(learner.token).post('/wallet/topups', { pesos: 200 });
    const { reference } = (res.body as { topup: { reference: string } }).topup;
    paymongo.pay(reference); // paid at GCash; the webhook never came

    const checked = await admin.post(`/admin/topups/${reference}/recheck`);
    expect(checked.status).toBe(200);
    expect(checked.body).toMatchObject({ topup: { reference, status: 'honey_added', honey: 190 } });
    await admin.post(`/admin/topups/${reference}/recheck`).expect(200);
    expect(await getWallet(learner.id)).toMatchObject({ balance: 190 });
    expect(await AuditLog.countDocuments({ action: 'topup.rechecked', 'details.reference': reference })).toBe(2);

    const saved = t.deps.paymongo;
    t.deps.paymongo = null;
    try {
      expect(errorCode(await admin.post(`/admin/topups/${reference}/recheck`))).toBe('topups_unavailable');
    } finally {
      t.deps.paymongo = saved;
    }
  });
});

describe('ledger audit', () => {
  it('rebuilds every wallet and points balance from the ledgers', async () => {
    const res = await admin.get('/admin/ledger-audit');
    expect(res.status).toBe(200);
    expect(res.body).toMatchObject({ clean: true, honey: { drift: [] }, points: { drift: [] } });
    expect((res.body as { honey: { checkedUsers: number } }).honey.checkedUsers).toBeGreaterThan(0);
  });
});
