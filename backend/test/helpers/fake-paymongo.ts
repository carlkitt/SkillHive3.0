import { createHmac } from 'node:crypto';
import type { Express } from 'express';
import request from 'supertest';
import { PaymongoError, type GcashCheckout, type PaymongoClient, type PaymongoIntent, type PaymongoPayment } from '../../src/modules/wallet/paymongo.js';

interface FakeIntent {
  id: string;
  amount: number;
  status: string;
  payments: PaymongoPayment[];
  hasPaymentError: boolean;
  reference: string;
  returnUrl: string;
}

/**
 * Stands in for PayMongo test mode: checkouts are created in memory, and the test decides
 * what the student does at GCash (`pay`, `fail`), as the test-mode Authorize / Fail page would.
 */
export class FakePaymongo implements PaymongoClient {
  readonly livemode = false;
  readonly intents = new Map<string, FakeIntent>();
  getIntentCalls = 0;
  /** The next checkout fails, as if PayMongo were down. */
  failNextCheckout = false;
  private counter = 0;

  createGcashCheckout(input: { amountCentavos: number; description: string; reference: string; returnUrl: string }): Promise<GcashCheckout> {
    if (this.failNextCheckout) {
      this.failNextCheckout = false;
      return Promise.reject(new PaymongoError(503, ['service_unavailable'], 'PayMongo is down'));
    }
    this.counter += 1;
    const id = `pi_test_${this.counter}`;
    this.intents.set(id, {
      id,
      amount: input.amountCentavos,
      status: 'awaiting_next_action',
      payments: [],
      hasPaymentError: false,
      reference: input.reference,
      returnUrl: input.returnUrl,
    });
    return Promise.resolve({
      intentId: id,
      paymentMethodId: `pm_test_${this.counter}`,
      checkoutUrl: `https://test-sources.paymongo.com/sources?id=${id}`,
      livemode: false,
    });
  }

  getIntent(intentId: string): Promise<PaymongoIntent> {
    this.getIntentCalls += 1;
    const intent = this.intents.get(intentId);
    if (!intent) return Promise.reject(new PaymongoError(404, ['resource_not_found'], 'No such intent'));
    return Promise.resolve({
      id: intent.id,
      status: intent.status,
      amount: intent.amount,
      currency: 'PHP',
      livemode: false,
      payments: intent.payments.map((p) => ({ ...p })),
      hasPaymentError: intent.hasPaymentError,
    });
  }

  intentFor(reference: string): FakeIntent {
    const intent = [...this.intents.values()].find((i) => i.reference === reference);
    if (!intent) throw new Error(`No fake intent for ${reference}`);
    return intent;
  }

  /** The student authorizes the payment in GCash. */
  pay(reference: string): PaymongoPayment {
    const intent = this.intentFor(reference);
    const payment = { id: `pay_test_${intent.id}`, status: 'paid', amount: intent.amount, currency: 'PHP' };
    intent.payments.push(payment);
    intent.status = 'succeeded';
    return payment;
  }

  /** The student fails (or backs out of) the GCash payment. */
  fail(reference: string): PaymongoPayment {
    const intent = this.intentFor(reference);
    const payment = { id: `pay_failed_${intent.id}_${intent.payments.length}`, status: 'failed', amount: intent.amount, currency: 'PHP' };
    intent.payments.push(payment);
    intent.status = 'awaiting_payment_method';
    intent.hasPaymentError = true;
    return payment;
  }
}

let eventCounter = 0;

/** A PayMongo webhook event as PayMongo sends it. */
export function paymongoEvent(
  type: string, // 'payment.paid', 'payment.failed', …
  payment: PaymongoPayment,
  intentId: string,
  options: { eventId?: string; livemode?: boolean } = {},
) {
  eventCounter += 1;
  return {
    data: {
      id: options.eventId ?? `evt_test_${eventCounter}`,
      type: 'event',
      attributes: {
        type,
        livemode: options.livemode ?? false,
        created_at: Math.floor(Date.now() / 1000),
        data: {
          id: payment.id,
          type: 'payment',
          attributes: {
            amount: payment.amount,
            currency: payment.currency,
            status: payment.status,
            payment_intent_id: intentId,
            source: { type: 'gcash' },
          },
        },
      },
    },
  };
}

/** The Paymongo-Signature header for `raw`, signed as PayMongo does. */
export function paymongoSignature(raw: string, secret: string, options: { live?: boolean; timestamp?: number } = {}): string {
  const t = options.timestamp ?? Math.floor(Date.now() / 1000);
  const sig = createHmac('sha256', secret).update(`${t}.${raw}`).digest('hex');
  return options.live ? `t=${t},te=,li=${sig}` : `t=${t},te=${sig},li=`;
}

/** Posts a webhook to the app; `signature` overrides the correct header (or `null` sends none). */
export function postWebhook(app: Express, body: unknown, secret: string, signature?: string | null) {
  const raw = typeof body === 'string' ? body : JSON.stringify(body);
  const req = request(app).post('/webhooks/paymongo').set('Content-Type', 'application/json');
  const header = signature === undefined ? paymongoSignature(raw, secret) : signature;
  return (header === null ? req : req.set('Paymongo-Signature', header)).send(raw);
}
