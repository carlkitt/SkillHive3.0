import { createHmac } from 'node:crypto';
import { describe, expect, it } from 'vitest';
import type { Deps } from '../src/deps.js';
import { dailyAt, every } from '../src/jobs/scheduler.js';
import { AppError } from '../src/lib/errors.js';
import { cashoutCentavos, localDate, payoutDateFor, quoteTopup } from '../src/modules/wallet/money.js';
import { createPaymongoClient, PaymongoError, verifyPaymongoSignature } from '../src/modules/wallet/paymongo.js';
import { testConfig } from './helpers/config.js';

const config = testConfig();
const MANILA = 'Asia/Manila';
/** A Manila wall-clock time as a Date ("2026-12-07 00:00" → 2026-12-06T16:00Z). */
const manila = (local: string) => new Date(`${local.replace(' ', 'T')}:00+08:00`);

describe('top-up rate', () => {
  it('₱20 → 19 Honey, ₱100 → 95, ₱5,000 → 4,750', () => {
    expect(quoteTopup(20, config.business.topup)).toEqual({ pesos: 20, pesoCentavos: 2000, honey: 19 });
    expect(quoteTopup(100, config.business.topup).honey).toBe(95);
    expect(quoteTopup(5000, config.business.topup).honey).toBe(4750);
  });

  it('refuses amounts off the ₱20 grid or outside ₱20–₱5,000', () => {
    for (const pesos of [0, 10, 30, 25.5, 5020, -20]) {
      expect(() => quoteTopup(pesos, config.business.topup), String(pesos)).toThrow(AppError);
    }
    try {
      quoteTopup(30, config.business.topup);
    } catch (err) {
      expect(err).toMatchObject({ code: 'invalid_topup_amount', message: 'Top up ₱20 to ₱5,000, in steps of ₱20.' });
    }
  });

  it('cash-out: 1 Honey = ₱1.00', () => {
    expect(cashoutCentavos(150, config.business.cashout)).toBe(15_000);
  });
});

describe('payout date (Asia/Manila, cut-off Saturday 11:59 PM)', () => {
  const pay = (local: string, cutoff = '23:59') => payoutDateFor(manila(local), MANILA, cutoff);

  it('Monday to Saturday → that week’s Sunday', () => {
    expect(pay('2026-12-07 00:00')).toBe('2026-12-13'); // Monday just after midnight (still Sunday in UTC)
    expect(pay('2026-12-08 12:00')).toBe('2026-12-13'); // Tuesday
    expect(pay('2026-12-09 09:30')).toBe('2026-12-13'); // Wednesday
    expect(pay('2026-12-10 18:45')).toBe('2026-12-13'); // Thursday
    expect(pay('2026-12-11 23:59')).toBe('2026-12-13'); // Friday
    expect(pay('2026-12-12 07:00')).toBe('2026-12-13'); // Saturday morning
    expect(pay('2026-12-12 23:59')).toBe('2026-12-13'); // Saturday, the last minute before the cut-off
  });

  it('Sunday → the next Sunday, from the first minute', () => {
    expect(pay('2026-12-13 00:00')).toBe('2026-12-20'); // still Saturday in UTC
    expect(pay('2026-12-13 10:00')).toBe('2026-12-20');
    expect(pay('2026-12-06 23:59')).toBe('2026-12-13');
  });

  it('a Saturday request after an earlier cut-off rolls a week', () => {
    expect(pay('2026-12-12 18:00', '18:00')).toBe('2026-12-13');
    expect(pay('2026-12-12 18:01', '18:00')).toBe('2026-12-20');
  });

  it('crosses months and years', () => {
    expect(pay('2026-12-29 10:00')).toBe('2027-01-03');
    expect(localDate(manila('2027-01-01 00:30'), MANILA)).toBe('2027-01-01');
  });
});

describe('PayMongo webhook signature', () => {
  const secret = 'whsk_test_secret';
  const body = Buffer.from('{"data":{"id":"evt_1"}}');
  const sign = (raw: Buffer | string, key = secret, t = 1765000000) =>
    createHmac('sha256', key).update(`${t}.${raw.toString()}`).digest('hex');

  it('accepts te in test mode and li in live mode', () => {
    const sig = sign(body);
    expect(verifyPaymongoSignature(`t=1765000000,te=${sig},li=`, body, secret, false)).toBe(true);
    expect(verifyPaymongoSignature(`t=1765000000,te=,li=${sig}`, body, secret, true)).toBe(true);
    expect(verifyPaymongoSignature(`t=1765000000,te=,li=${sig}`, body, secret, false)).toBe(false);
    expect(verifyPaymongoSignature(`t=1765000000,te=${sig},li=`, body, secret, true)).toBe(false);
  });

  it('refuses a changed body, a changed timestamp, another secret and junk headers', () => {
    const sig = sign(body);
    expect(verifyPaymongoSignature(`t=1765000000,te=${sig}`, Buffer.from('{"data":{"id":"evt_2"}}'), secret, false)).toBe(false);
    expect(verifyPaymongoSignature(`t=1765000001,te=${sig}`, body, secret, false)).toBe(false);
    expect(verifyPaymongoSignature(`t=1765000000,te=${sign(body, 'whsk_other')}`, body, secret, false)).toBe(false);
    for (const header of [undefined, '', 'garbage', `te=${sig}`, 't=abc,te=00', `t=1765000000,te=${sig.slice(2)}`]) {
      expect(verifyPaymongoSignature(header, body, secret, false), String(header)).toBe(false);
    }
  });
});

describe('PayMongo client', () => {
  function recordingFetch(responses: { status?: number; body: unknown }[]) {
    const calls: { url: string; method: string; headers: Record<string, string>; body: unknown }[] = [];
    const fetchImpl = ((url: string, init: RequestInit) => {
      calls.push({
        url,
        method: init.method ?? 'GET',
        headers: init.headers as Record<string, string>,
        body: init.body ? JSON.parse(init.body as string) : undefined,
      });
      const next = responses.shift()!;
      return Promise.resolve(new Response(JSON.stringify(next.body), { status: next.status ?? 200 }));
    }) as unknown as typeof fetch;
    return { calls, fetchImpl };
  }
  const intent = (status: string, extra: object = {}) => ({
    data: { id: 'pi_1', attributes: { status, amount: 2000, currency: 'PHP', livemode: false, payments: [], ...extra } },
  });

  it('creates an intent, a GCash method and attaches it, returning the checkout URL', async () => {
    const { calls, fetchImpl } = recordingFetch([
      { body: intent('awaiting_payment_method') },
      { body: { data: { id: 'pm_1' } } },
      { body: intent('awaiting_next_action', { next_action: { type: 'redirect', redirect: { url: 'https://pm.link/gcash/1' } } }) },
    ]);
    const client = createPaymongoClient('sk_test_abc', { fetch: fetchImpl });
    expect(client.livemode).toBe(false);
    const checkout = await client.createGcashCheckout({
      amountCentavos: 2000,
      description: 'SkillHive Honey top-up TU-20261207-AAAAAA',
      reference: 'TU-20261207-AAAAAA',
      returnUrl: 'https://hive.example.ts.net/pay/return?ref=TU-20261207-AAAAAA',
    });
    expect(checkout).toEqual({ intentId: 'pi_1', paymentMethodId: 'pm_1', checkoutUrl: 'https://pm.link/gcash/1', livemode: false });

    expect(calls.map((c) => `${c.method} ${c.url}`)).toEqual([
      'POST https://api.paymongo.com/v1/payment_intents',
      'POST https://api.paymongo.com/v1/payment_methods',
      'POST https://api.paymongo.com/v1/payment_intents/pi_1/attach',
    ]);
    expect(calls[0]!.headers['Authorization']).toBe(`Basic ${Buffer.from('sk_test_abc:').toString('base64')}`);
    expect(calls[0]!.body).toEqual({
      data: {
        attributes: {
          amount: 2000,
          currency: 'PHP',
          payment_method_allowed: ['gcash'],
          capture_type: 'automatic',
          description: 'SkillHive Honey top-up TU-20261207-AAAAAA',
          metadata: { reference: 'TU-20261207-AAAAAA' },
        },
      },
    });
    expect(calls[1]!.body).toEqual({ data: { attributes: { type: 'gcash' } } });
    expect(calls[2]!.body).toEqual({
      data: { attributes: { payment_method: 'pm_1', return_url: 'https://hive.example.ts.net/pay/return?ref=TU-20261207-AAAAAA' } },
    });
    expect(createPaymongoClient('sk_live_abc', { fetch: fetchImpl }).livemode).toBe(true);
  });

  it('reads an intent’s payments and turns PayMongo errors into PaymongoError', async () => {
    const { fetchImpl } = recordingFetch([
      {
        body: intent('succeeded', {
          payments: [{ id: 'pay_1', attributes: { status: 'paid', amount: 2000, currency: 'PHP', fee: 50 } }],
        }),
      },
      { status: 400, body: { errors: [{ code: 'parameter_below_minimum', detail: 'amount is too low' }] } },
    ]);
    const client = createPaymongoClient('sk_test_abc', { fetch: fetchImpl });
    expect(await client.getIntent('pi_1')).toEqual({
      id: 'pi_1',
      status: 'succeeded',
      amount: 2000,
      currency: 'PHP',
      livemode: false,
      payments: [{ id: 'pay_1', status: 'paid', amount: 2000, currency: 'PHP', fee: 50 }],
      hasPaymentError: false,
    });
    const err = await client.getIntent('pi_2').catch((e: unknown) => e);
    expect(err).toBeInstanceOf(PaymongoError);
    expect(err).toMatchObject({ status: 400, codes: ['parameter_below_minimum'] });
    expect((err as Error).message).not.toContain('sk_test_abc');
  });
});

describe('job timing', () => {
  const deps = { config } as Deps;

  it('every: runs at once, then after each interval', () => {
    const due = every(60_000);
    const t0 = new Date('2026-12-07T00:00:00Z');
    expect(due(t0, null)).toBe(true);
    expect(due(new Date(t0.getTime() + 59_000), t0)).toBe(false);
    expect(due(new Date(t0.getTime() + 60_000), t0)).toBe(true);
  });

  it('dailyAt: once per Manila day, from the given time', () => {
    const due = dailyAt('03:00');
    expect(due(manila('2026-12-07 02:59'), null, deps)).toBe(false);
    expect(due(manila('2026-12-07 03:00'), null, deps)).toBe(true);
    expect(due(manila('2026-12-07 15:00'), manila('2026-12-07 03:00'), deps)).toBe(false);
    expect(due(manila('2026-12-08 02:00'), manila('2026-12-07 03:00'), deps)).toBe(false);
    expect(due(manila('2026-12-08 03:01'), manila('2026-12-07 03:00'), deps)).toBe(true);
    // Started at 01:00 (ran nothing then): runs at 03:00 the same day.
    expect(due(manila('2026-12-08 03:00'), manila('2026-12-08 01:00'), deps)).toBe(true);
  });
});
