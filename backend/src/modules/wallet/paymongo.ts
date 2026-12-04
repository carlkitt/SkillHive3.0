import { createHmac, timingSafeEqual } from 'node:crypto';
import { z } from 'zod';

/**
 * The PayMongo calls SkillHive makes (Payment Intent workflow with GCash), behind an interface
 * so tests can use a fake. Docs: https://docs.paymongo.com (create / attach / retrieve a
 * PaymentIntent, create a PaymentMethod, webhooks).
 */

export interface PaymongoPayment {
  id: string;
  status: string;
  amount: number;
  currency: string;
}

export interface PaymongoIntent {
  id: string;
  /** awaiting_payment_method · awaiting_next_action · processing · succeeded */
  status: string;
  amount: number;
  currency: string;
  livemode: boolean;
  payments: PaymongoPayment[];
  hasPaymentError: boolean;
}

export interface GcashCheckout {
  intentId: string;
  paymentMethodId: string;
  checkoutUrl: string;
  livemode: boolean;
}

export interface PaymongoClient {
  /** True with a live secret key (sk_live_…): real money. */
  readonly livemode: boolean;
  /** Creates a payment intent for GCash, attaches a GCash payment method and returns where to pay. */
  createGcashCheckout(input: { amountCentavos: number; description: string; reference: string; returnUrl: string }): Promise<GcashCheckout>;
  getIntent(intentId: string): Promise<PaymongoIntent>;
}

export class PaymongoError extends Error {
  override name = 'PaymongoError';
  constructor(
    readonly status: number,
    readonly codes: string[],
    message: string,
  ) {
    super(message);
  }
}

const paymentSchema = z.object({
  id: z.string(),
  attributes: z.looseObject({ status: z.string(), amount: z.number(), currency: z.string() }),
});

const intentSchema = z.object({
  data: z.object({
    id: z.string(),
    attributes: z.looseObject({
      status: z.string(),
      amount: z.number(),
      currency: z.string(),
      livemode: z.boolean(),
      payments: z.array(paymentSchema).nullish(),
      last_payment_error: z.unknown().optional(),
      next_action: z
        .looseObject({ type: z.string().optional(), redirect: z.looseObject({ url: z.string() }).nullish() })
        .nullish(),
    }),
  }),
});

const idSchema = z.object({ data: z.object({ id: z.string() }) });

const errorBodySchema = z.object({ errors: z.array(z.looseObject({ code: z.string().optional(), detail: z.string().optional() })) });

function toIntent(body: z.infer<typeof intentSchema>): PaymongoIntent {
  const a = body.data.attributes;
  return {
    id: body.data.id,
    status: a.status,
    amount: a.amount,
    currency: a.currency,
    livemode: a.livemode,
    payments: (a.payments ?? []).map((p) => ({ id: p.id, ...p.attributes })),
    hasPaymentError: a.last_payment_error !== undefined && a.last_payment_error !== null,
  };
}

export interface PaymongoClientOptions {
  fetch?: typeof fetch;
  baseUrl?: string;
  timeoutMs?: number;
}

export function createPaymongoClient(secretKey: string, options: PaymongoClientOptions = {}): PaymongoClient {
  const fetchImpl = options.fetch ?? fetch;
  const baseUrl = options.baseUrl ?? 'https://api.paymongo.com/v1';
  const timeoutMs = options.timeoutMs ?? 15_000;
  // HTTP Basic: the secret key as the user name, no password.
  const authorization = `Basic ${Buffer.from(`${secretKey}:`).toString('base64')}`;

  async function call<T extends z.ZodType>(schema: T, method: 'GET' | 'POST', path: string, attributes?: object): Promise<z.infer<T>> {
    const res = await fetchImpl(`${baseUrl}${path}`, {
      method,
      headers: { Authorization: authorization, Accept: 'application/json', 'Content-Type': 'application/json' },
      body: attributes ? JSON.stringify({ data: { attributes } }) : undefined,
      signal: AbortSignal.timeout(timeoutMs),
    });
    const body: unknown = await res.json().catch(() => null);
    if (!res.ok) {
      const errors = errorBodySchema.safeParse(body);
      const list = errors.success ? errors.data.errors : [];
      const detail = list.map((e) => e.detail ?? e.code).filter(Boolean).join('; ');
      throw new PaymongoError(res.status, list.map((e) => e.code ?? 'unknown'), `PayMongo ${method} ${path} → ${res.status}${detail ? `: ${detail}` : ''}`);
    }
    const parsed = schema.safeParse(body);
    if (!parsed.success) throw new PaymongoError(res.status, ['unexpected_response'], `PayMongo ${method} ${path}: unexpected response shape`);
    return parsed.data;
  }

  return {
    livemode: secretKey.startsWith('sk_live_'),

    async createGcashCheckout({ amountCentavos, description, reference, returnUrl }) {
      const intent = await call(intentSchema, 'POST', '/payment_intents', {
        amount: amountCentavos,
        currency: 'PHP',
        payment_method_allowed: ['gcash'],
        capture_type: 'automatic',
        description,
        // String values only; no personal data, just our reference.
        metadata: { reference },
      });
      const method = await call(idSchema, 'POST', '/payment_methods', { type: 'gcash' });
      // With the secret key no client_key is needed. return_url is required for GCash.
      const attached = await call(intentSchema, 'POST', `/payment_intents/${encodeURIComponent(intent.data.id)}/attach`, {
        payment_method: method.data.id,
        return_url: returnUrl,
      });
      const checkoutUrl = attached.data.attributes.next_action?.redirect?.url;
      if (!checkoutUrl) throw new PaymongoError(200, ['no_redirect'], 'PayMongo did not return a GCash checkout URL');
      return { intentId: intent.data.id, paymentMethodId: method.data.id, checkoutUrl, livemode: attached.data.attributes.livemode };
    },

    async getIntent(intentId) {
      return toIntent(await call(intentSchema, 'GET', `/payment_intents/${encodeURIComponent(intentId)}`));
    },
  };
}

/**
 * Checks the `Paymongo-Signature` header ("t=<unix time>,te=<test sig>,li=<live sig>"): the
 * signature is HMAC-SHA256 (hex) of "<t>.<raw body>" with the webhook's secret key (whsk_…).
 * `te` is compared in test mode, `li` in live mode.
 */
export function verifyPaymongoSignature(header: string | undefined, rawBody: Buffer, secret: string, livemode: boolean): boolean {
  if (!header) return false;
  const fields = new Map(
    header.split(',').map((part) => {
      const at = part.indexOf('=');
      return [part.slice(0, at).trim(), part.slice(at + 1).trim()] as const;
    }),
  );
  const timestamp = fields.get('t');
  const given = fields.get(livemode ? 'li' : 'te');
  if (!timestamp || !/^\d+$/.test(timestamp) || !given || !/^[0-9a-f]{64}$/i.test(given)) return false;
  const expected = createHmac('sha256', secret).update(`${timestamp}.`).update(rawBody).digest();
  return timingSafeEqual(expected, Buffer.from(given, 'hex'));
}
