/**
 * A stand-in for PayMongo's GCash test checkout, for `npm run dev:memory -- --fake-gcash` only.
 * It lives in scripts/ (never in src/), so a real server can't be started with it.
 *
 * A top-up gets a checkout URL on a small local page with Authorize and Fail, like PayMongo's
 * test-mode page. Either button sends the browser to the API's /pay/return page, which hands
 * back to the app; the app then asks GET /wallet/topups/:ref, which checks this fake (as it
 * would check PayMongo) and adds the Honey.
 */
import { createServer, type Server } from 'node:http';
import { PaymongoError, type GcashCheckout, type PaymongoClient, type PaymongoIntent, type PaymongoPayment } from '../src/modules/wallet/paymongo.js';

interface DevIntent {
  id: string;
  amount: number;
  status: string;
  payments: PaymongoPayment[];
  hasPaymentError: boolean;
  reference: string;
  description: string;
  returnUrl: string;
}

export class DevGcash implements PaymongoClient {
  readonly livemode = false;
  private readonly intents = new Map<string, DevIntent>();
  private counter = 0;

  /** `pageBase`: where the checkout pages are served, e.g. http://localhost:4002. */
  constructor(private readonly pageBase: string) {}

  createGcashCheckout(input: { amountCentavos: number; description: string; reference: string; returnUrl: string }): Promise<GcashCheckout> {
    this.counter += 1;
    const id = `pi_dev_${this.counter}`;
    this.intents.set(id, {
      id,
      amount: input.amountCentavos,
      status: 'awaiting_next_action',
      payments: [],
      hasPaymentError: false,
      reference: input.reference,
      description: input.description,
      returnUrl: input.returnUrl,
    });
    return Promise.resolve({ intentId: id, paymentMethodId: `pm_dev_${this.counter}`, checkoutUrl: `${this.pageBase}/checkout/${id}`, livemode: false });
  }

  getIntent(intentId: string): Promise<PaymongoIntent> {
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

  intent(id: string): DevIntent | undefined {
    return this.intents.get(id);
  }

  /** Authorize: the payment succeeds. */
  pay(id: string): DevIntent | undefined {
    const intent = this.intents.get(id);
    if (!intent || intent.status === 'succeeded') return intent;
    intent.payments.push({ id: `pay_dev_${intent.id}`, status: 'paid', amount: intent.amount, currency: 'PHP' });
    intent.status = 'succeeded';
    return intent;
  }

  /** Fail: the student backs out or GCash declines. */
  fail(id: string): DevIntent | undefined {
    const intent = this.intents.get(id);
    if (!intent || intent.status === 'succeeded') return intent;
    intent.payments.push({ id: `pay_dev_failed_${intent.id}_${intent.payments.length}`, status: 'failed', amount: intent.amount, currency: 'PHP' });
    intent.status = 'awaiting_payment_method';
    intent.hasPaymentError = true;
    return intent;
  }
}

const escape = (s: string) => s.replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);

function checkoutPage(intent: DevIntent): string {
  const pesos = (intent.amount / 100).toLocaleString('en-PH', { style: 'currency', currency: 'PHP' });
  const done = intent.status === 'succeeded';
  return `<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Test GCash checkout</title>
<style>
body{font-family:system-ui,sans-serif;background:#f4f4f8;margin:0;display:grid;place-items:center;min-height:100vh;color:#22180f}
main{background:#fff;border-radius:16px;padding:28px;max-width:360px;width:calc(100% - 48px);box-shadow:0 4px 24px #0001}
h1{font-size:20px;margin:0 0 4px}.note{color:#6f6a75;font-size:14px;margin:0 0 20px}
.amount{font-size:32px;font-weight:700;margin:8px 0}.ref{font-family:monospace;color:#6f6a75}
form{display:inline}button{font:inherit;border:0;border-radius:12px;padding:12px 20px;margin:16px 8px 0 0;cursor:pointer}
.pay{background:#0a6cff;color:#fff}.fail{background:#e4e4ec;color:#22180f}
</style></head><body><main>
<h1>Test GCash checkout</h1>
<p class="note">SkillHive dev server: no real money moves.</p>
<div>${escape(intent.description)}</div>
<div class="amount">${escape(pesos)}</div>
<div class="ref">${escape(intent.reference)}</div>
${
  done
    ? '<p>Already paid. You can go back to SkillHive.</p>'
    : `<form method="post" action="/checkout/${escape(intent.id)}/authorize"><button class="pay" id="authorize">Authorize</button></form>
<form method="post" action="/checkout/${escape(intent.id)}/fail"><button class="fail" id="fail">Fail</button></form>`
}
</main></body></html>`;
}

/** Serves the checkout pages on 127.0.0.1:`port`. */
export function startGcashPages(port: number, gcash: DevGcash): Server {
  const server = createServer((req, res) => {
    const url = new URL(req.url ?? '/', 'http://localhost');
    const match = /^\/checkout\/(pi_dev_\d+)(?:\/(authorize|fail))?$/.exec(url.pathname);
    const intent = match ? gcash.intent(match[1]!) : undefined;
    if (!match || !intent) {
      res.writeHead(404, { 'Content-Type': 'text/plain' }).end('No such checkout.');
      return;
    }
    const action = match[2];
    if (!action && req.method === 'GET') {
      res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store' }).end(checkoutPage(intent));
      return;
    }
    if (action && req.method === 'POST') {
      if (action === 'authorize') gcash.pay(intent.id);
      else gcash.fail(intent.id);
      // Back to the API's return page, which reopens the app (skillhive://wallet?topup=…).
      res.writeHead(303, { Location: intent.returnUrl }).end();
      return;
    }
    res.writeHead(405, { 'Content-Type': 'text/plain' }).end('Not allowed.');
  });
  server.listen(port, '127.0.0.1');
  return server;
}
