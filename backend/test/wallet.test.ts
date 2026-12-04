import request from 'supertest';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { HoneyTransaction } from '../src/models/honey-transaction.js';
import { Notification } from '../src/models/notification.js';
import { Payment } from '../src/models/payment.js';
import { reconcileTopups } from '../src/modules/wallet/topups.service.js';
import { setupTestApp, type TestHarness } from './helpers/app.js';
import { bearer, createTestUser, loginAs, type ErrorBody } from './helpers/factories.js';
import { FakePaymongo, paymongoEvent, paymongoSignature, postWebhook } from './helpers/fake-paymongo.js';

const SECRET = 'whsk_test_skillhive';
const paymongo = new FakePaymongo();
let t: TestHarness;
let ana: string; // learner
let anaId: string;
let ben: string; // another learner

beforeAll(async () => {
  t = await setupTestApp({ PAYMONGO_SECRET_KEY: 'sk_test_unused', PAYMONGO_WEBHOOK_SECRET: SECRET }, undefined, { paymongo });
  anaId = (await createTestUser(t.deps, { username: 'w.ana', fullName: 'Ana Reyes' })).id;
  await createTestUser(t.deps, { username: 'w.ben' });
  ana = (await loginAs(t.app, 'w.ana')).accessToken;
  ben = (await loginAs(t.app, 'w.ben')).accessToken;
});

afterAll(async () => {
  await t.close();
});

const as = (token: string) => ({
  get: (path: string) => request(t.app).get(`/api/v1${path}`).set('Authorization', bearer(token)),
  post: (path: string, body: object = {}) => request(t.app).post(`/api/v1${path}`).set('Authorization', bearer(token)).send(body),
});
const errorCode = (res: request.Response) => (res.body as ErrorBody).error.code;

interface TopupBody {
  topup: { reference: string; pesos: number; honey: number; status: string; checkoutUrl?: string; expiresAt: string };
}

async function startTopup(token: string, pesos: number) {
  const res = await as(token).post('/wallet/topups', { pesos });
  expect(res.status, JSON.stringify(res.body)).toBe(201);
  return (res.body as TopupBody).topup;
}

async function balanceOf(token: string) {
  return ((await as(token).get('/wallet')).body as { wallet: { balance: number; cashable: number } }).wallet;
}

/** Simulates the student paying in GCash, then PayMongo calling the webhook. */
async function payAndNotify(reference: string, eventId?: string) {
  const payment = paymongo.pay(reference);
  return postWebhook(t.app, paymongoEvent('payment.paid', payment, paymongo.intentFor(reference).id, { eventId }), SECRET);
}

describe('wallet', () => {
  it('starts empty and offers the packs from the proposal', async () => {
    const res = await as(ana).get('/wallet');
    expect(res.status).toBe(200);
    expect(res.body).toEqual({
      wallet: { balance: 0, cashable: 0, cashoutHeld: 0 },
      topups: {
        available: true,
        honeyPer100Pesos: 95,
        minPesos: 20,
        maxPesos: 5000,
        stepPesos: 20,
        packs: [
          { pesos: 100, honey: 95 },
          { pesos: 200, honey: 190 },
          { pesos: 500, honey: 475 },
          { pesos: 1000, honey: 950 },
        ],
      },
      pendingTopups: [],
    });
    expect((await request(t.app).get('/api/v1/wallet')).status).toBe(401);
  });
});

describe('GCash top-up', () => {
  it('₱20 → 19 Honey, end to end: checkout, webhook, wallet and ledger', async () => {
    const topup = await startTopup(ana, 20);
    expect(topup).toMatchObject({ pesos: 20, honey: 19, status: 'awaiting_gcash' });
    expect(topup.reference).toMatch(/^TU-\d{8}-[A-Z0-9]{6}$/);
    expect(topup.checkoutUrl).toMatch(/^https:\/\/test-sources\.paymongo\.com\//);

    const intent = paymongo.intentFor(topup.reference);
    expect(intent.amount).toBe(2000);
    expect(intent.returnUrl).toBe(`${t.config.server.publicBaseUrl}/pay/return?ref=${topup.reference}`);
    expect((await as(ana).get('/wallet')).body).toMatchObject({ pendingTopups: [{ reference: topup.reference }] });

    const hook = await payAndNotify(topup.reference);
    expect(hook.status).toBe(200);
    expect(hook.body).toEqual({ received: true, outcome: 'processed' });

    expect(await balanceOf(ana)).toEqual({ balance: 19, cashable: 0, cashoutHeld: 0 });
    expect(await Notification.find({ user: anaId, type: 'topup.credited' }).lean()).toEqual([
      expect.objectContaining({ title: 'Honey added', body: '19 Honey from your ₱20 GCash top-up is in your wallet.' }),
    ]);
    const status = await as(ana).get(`/wallet/topups/${topup.reference}`);
    expect(status.body).toMatchObject({ topup: { status: 'honey_added', honey: 19 } });
    expect((status.body as TopupBody).topup.checkoutUrl).toBeUndefined();

    const history = await as(ana).get('/wallet/transactions');
    expect(history.body).toMatchObject({
      items: [{ type: 'topup', amount: 19, balanceAfter: 19, ref: { kind: 'payment' } }],
      page: 1,
      hasMore: false,
    });
    expect((history.body as { items: { note: string }[] }).items[0]!.note).toContain(topup.reference);
  });

  it('refuses amounts off the ₱20 grid or outside the limits', async () => {
    for (const pesos of [10, 30, 5020]) {
      const res = await as(ana).post('/wallet/topups', { pesos });
      expect(res.status, String(pesos)).toBe(400);
      expect(errorCode(res)).toBe('invalid_topup_amount');
    }
    expect(errorCode(await as(ana).post('/wallet/topups', { pesos: 20.5 }))).toBe('validation_failed');
  });

  it('a duplicate webhook credits once, even when deliveries arrive together', async () => {
    const topup = await startTopup(ana, 100);
    const before = (await balanceOf(ana)).balance;
    const payment = paymongo.pay(topup.reference);
    const intentId = paymongo.intentFor(topup.reference).id;
    const event = paymongoEvent('payment.paid', payment, intentId, { eventId: 'evt_dup_1' });

    const first = await postWebhook(t.app, event, SECRET);
    const again = await postWebhook(t.app, event, SECRET);
    expect([first.body, again.body]).toEqual([
      { received: true, outcome: 'processed' },
      { received: true, outcome: 'duplicate' },
    ]);
    // The same payment under a new event ID changes nothing either.
    const other = await postWebhook(t.app, paymongoEvent('payment.paid', payment, intentId), SECRET);
    expect(other.body).toEqual({ received: true, outcome: 'ignored' });
    expect((await balanceOf(ana)).balance).toBe(before + 95);

    // A fresh top-up: 5 copies of one event and 3 other events for the same payment, all at once.
    const second = await startTopup(ana, 200);
    const paid = paymongo.pay(second.reference);
    const id2 = paymongo.intentFor(second.reference).id;
    const same = paymongoEvent('payment.paid', paid, id2, { eventId: 'evt_dup_2' });
    const results = await Promise.all([
      ...Array.from({ length: 5 }, () => postWebhook(t.app, same, SECRET)),
      ...Array.from({ length: 3 }, () => postWebhook(t.app, paymongoEvent('payment.paid', paid, id2), SECRET)),
    ]);
    expect(results.every((r) => r.status === 200)).toBe(true);
    expect(results.filter((r) => (r.body as { outcome: string }).outcome === 'processed')).toHaveLength(1);
    expect((await balanceOf(ana)).balance).toBe(before + 95 + 190);
    expect(await HoneyTransaction.countDocuments({ idempotencyKey: `topup:${second.reference}` })).toBe(1);
  });

  it('refuses a webhook with a bad or missing signature, and moves no Honey', async () => {
    const topup = await startTopup(ben, 20);
    const payment = paymongo.pay(topup.reference);
    const event = paymongoEvent('payment.paid', payment, paymongo.intentFor(topup.reference).id);
    const raw = JSON.stringify(event);

    const cases = [
      postWebhook(t.app, event, 'whsk_wrong_secret'),
      postWebhook(t.app, event, SECRET, null),
      postWebhook(t.app, event, SECRET, 'garbage'),
      // Signed correctly, then changed on the way (amount bumped).
      postWebhook(t.app, raw.replace('"amount":2000', '"amount":200000'), SECRET, paymongoSignature(raw, SECRET)),
      // A live-mode signature while the server runs in test mode.
      postWebhook(t.app, event, SECRET, paymongoSignature(raw, SECRET, { live: true })),
    ];
    for (const res of await Promise.all(cases)) {
      expect(res.status).toBe(401);
      expect(errorCode(res)).toBe('invalid_signature');
    }
    expect(await balanceOf(ben)).toMatchObject({ balance: 0 });

    // A correctly signed event for the other mode is ignored too.
    const live = paymongoEvent('payment.paid', payment, paymongo.intentFor(topup.reference).id, { livemode: true });
    expect((await postWebhook(t.app, live, SECRET)).body).toEqual({ received: true, outcome: 'ignored' });
    expect(await balanceOf(ben)).toMatchObject({ balance: 0 });
  });

  it('a late or missing webhook: the reconcile job asks PayMongo and credits', async () => {
    const before = (await balanceOf(ben)).balance;
    const topup = await startTopup(ben, 40);
    paymongo.pay(topup.reference); // paid at GCash, but the webhook never comes

    await reconcileTopups(t.deps); // too soon: the webhook gets 2 minutes first
    expect((await Payment.findOne({ reference: topup.reference }).lean())!.status).toBe('awaiting_gcash');

    t.clock.advanceMinutes(3);
    const result = await reconcileTopups(t.deps);
    expect(result.checked).toBeGreaterThanOrEqual(1);
    expect((await Payment.findOne({ reference: topup.reference }).lean())!.status).toBe('honey_added');
    ben = (await loginAs(t.app, 'w.ben')).accessToken;
    // 38 for this one, plus 19 for the ₱20 top-up above whose webhooks were refused: PayMongo
    // says it was paid, so it is credited too.
    expect((await balanceOf(ben)).balance).toBe(before + 38 + 19);

    // The webhook finally arrives: nothing more happens.
    const payment = paymongo.intentFor(topup.reference).payments[0]!;
    const late = await postWebhook(t.app, paymongoEvent('payment.paid', payment, paymongo.intentFor(topup.reference).id), SECRET);
    expect(late.body).toEqual({ received: true, outcome: 'ignored' });
    expect((await balanceOf(ben)).balance).toBe(before + 38 + 19);
  });

  it('the app’s status check asks PayMongo when the webhook is slow', async () => {
    ana = (await loginAs(t.app, 'w.ana')).accessToken;
    const topup = await startTopup(ana, 60);
    const before = (await balanceOf(ana)).balance;
    paymongo.pay(topup.reference);
    const res = await as(ana).get(`/wallet/topups/${topup.reference}`);
    expect(res.body).toMatchObject({ topup: { status: 'honey_added', honey: 57 } });
    expect((await balanceOf(ana)).balance).toBe(before + 57);
  });

  it('a failed GCash payment adds nothing; if PayMongo later says paid, the Honey still lands', async () => {
    const topup = await startTopup(ben, 20);
    const failed = paymongo.fail(topup.reference);
    const res = await postWebhook(t.app, paymongoEvent('payment.failed', failed, paymongo.intentFor(topup.reference).id), SECRET);
    expect(res.body).toEqual({ received: true, outcome: 'processed' });
    expect((await as(ben).get(`/wallet/topups/${topup.reference}`)).body).toMatchObject({
      topup: { status: 'failed', failureReason: 'GCash payment was not completed.' },
    });
    const before = (await balanceOf(ben)).balance;

    await payAndNotify(topup.reference);
    expect((await as(ben).get(`/wallet/topups/${topup.reference}`)).body).toMatchObject({ topup: { status: 'honey_added' } });
    expect((await balanceOf(ben)).balance).toBe(before + 19);
  });

  it('expires after 30 minutes, but a payment GCash still took within 4 hours is credited', async () => {
    const topup = await startTopup(ben, 80);
    t.clock.advanceMinutes(31);
    const result = await reconcileTopups(t.deps);
    expect(result.expired).toBeGreaterThanOrEqual(1);
    expect((await Payment.findOne({ reference: topup.reference }).lean())!.status).toBe('expired');
    ben = (await loginAs(t.app, 'w.ben')).accessToken;
    expect((await as(ben).get('/wallet')).body).toMatchObject({ pendingTopups: [] });
    const before = (await balanceOf(ben)).balance;

    paymongo.pay(topup.reference); // the student finishes in GCash at minute 40
    t.clock.advanceMinutes(16);
    await reconcileTopups(t.deps);
    expect((await Payment.findOne({ reference: topup.reference }).lean())!.status).toBe('honey_added');
    ben = (await loginAs(t.app, 'w.ben')).accessToken;
    expect((await balanceOf(ben)).balance).toBe(before + 76);
  });

  it('never credits a payment whose amount doesn’t match the top-up', async () => {
    const topup = await startTopup(ben, 20);
    const payment = paymongo.pay(topup.reference);
    const res = await postWebhook(t.app, paymongoEvent('payment.paid', { ...payment, amount: 500_000 }, paymongo.intentFor(topup.reference).id), SECRET);
    expect(res.body).toEqual({ received: true, outcome: 'ignored' });
    expect((await Payment.findOne({ reference: topup.reference }).lean())!.status).toBe('awaiting_gcash');
  });

  it('ignores events for payments that aren’t ours', async () => {
    const stranger = { id: 'pay_x', status: 'paid', amount: 2000, currency: 'PHP' };
    expect((await postWebhook(t.app, paymongoEvent('payment.paid', stranger, 'pi_not_ours'), SECRET)).body).toEqual({
      received: true,
      outcome: 'ignored',
    });
    expect((await postWebhook(t.app, paymongoEvent('source.chargeable', stranger, 'pi_not_ours'), SECRET)).status).toBe(200);
  });

  it('limits open top-ups, and survives PayMongo being down', async () => {
    const carl = await createTestUser(t.deps, { username: 'w.carl' });
    const token = (await loginAs(t.app, carl.username)).accessToken;
    for (let i = 0; i < 3; i++) await startTopup(token, 20);
    expect(errorCode(await as(token).post('/wallet/topups', { pesos: 20 }))).toBe('too_many_pending_topups');

    const dina = await createTestUser(t.deps, { username: 'w.dina' });
    const dinaToken = (await loginAs(t.app, dina.username)).accessToken;
    paymongo.failNextCheckout = true;
    const down = await as(dinaToken).post('/wallet/topups', { pesos: 20 });
    expect(down.status).toBe(502);
    expect(errorCode(down)).toBe('payment_provider_error');
    expect(await Payment.findOne({ user: dina.id }).lean()).toMatchObject({ status: 'failed' });
  });

  it('is off without PayMongo keys', async () => {
    ana = (await loginAs(t.app, 'w.ana')).accessToken; // the clock moved past the old token
    ben = (await loginAs(t.app, 'w.ben')).accessToken;
    t.deps.paymongo = null;
    try {
      const res = await as(ana).post('/wallet/topups', { pesos: 20 });
      expect(res.status).toBe(503);
      expect(errorCode(res)).toBe('topups_unavailable');
      expect((await as(ana).get('/wallet')).body).toMatchObject({ topups: { available: false } });
      expect((await postWebhook(t.app, { data: {} }, SECRET)).status).toBe(503);
    } finally {
      t.deps.paymongo = paymongo;
    }
  });

  it('shows a top-up only to its owner', async () => {
    const mine = (await Payment.findOne({ user: anaId }).lean())!;
    expect((await as(ben).get(`/wallet/topups/${mine.reference}`)).status).toBe(404);
    expect((await as(ana).get('/wallet/topups/not-a-reference')).status).toBe(404);
    const benHistory = (await as(ben).get('/wallet/transactions')).body as { items: { note?: string }[] };
    expect(benHistory.items.some((i) => i.note?.includes(mine.reference))).toBe(false);
  });
});

describe('GCash return page', () => {
  it('sends the student back to the app', async () => {
    const res = await request(t.app).get('/pay/return?ref=TU-20261207-ABC234');
    expect(res.status).toBe(200);
    expect(res.type).toBe('text/html');
    expect(res.text).toContain('skillhive://wallet?topup=TU-20261207-ABC234');
    expect(res.headers['cache-control']).toBe('no-store');
  });

  it('never echoes what it was given', async () => {
    const res = await request(t.app).get('/pay/return?ref=%3Cscript%3Ealert(1)%3C%2Fscript%3E');
    expect(res.status).toBe(200);
    expect(res.text).not.toContain('<script');
    expect(res.text).toContain('skillhive://wallet"');
  });

  it('exists only on the public listener', async () => {
    expect((await request(t.adminApp).get('/pay/return')).status).toBe(404);
    expect((await request(t.adminApp).post('/webhooks/paymongo').send({})).status).toBe(404);
  });
});
