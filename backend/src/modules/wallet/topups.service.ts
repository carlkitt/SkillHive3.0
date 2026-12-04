import type { ClientSession, Types } from 'mongoose';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { withTransaction } from '../../db/connect.js';
import { duplicateKeyField } from '../../db/errors.js';
import { randomCode } from '../../lib/crypto.js';
import { AppError, conflict, notFound } from '../../lib/errors.js';
import { Payment, type PaymentDoc, type PaymentStatus } from '../../models/payment.js';
import { WebhookEvent } from '../../models/webhook-event.js';
import { notify } from '../notifications/notifications.service.js';
import { localDate, quoteTopup } from './money.js';
import { PaymongoError, type PaymongoIntent } from './paymongo.js';
import { credit, type WalletState } from './wallet.service.js';

/**
 * GCash top-ups through PayMongo (BUILD_PLAN §7, "PayMongo GCash flow"). Honey is added in
 * exactly one place, `creditPaidTopup`, which the webhook, the reconcile job and the app's
 * status check all go through.
 */

const MINUTE = 60_000;
/** At most this many top-ups waiting for GCash per user. */
const MAX_PENDING = 3;
/** The job asks PayMongo about a top-up still waiting after this long (the webhook may be late)… */
const RECONCILE_AFTER_MS = 2 * MINUTE;
/** …and again every minute after that. */
const RECHECK_EVERY_MS = MINUTE;
/** PayMongo keeps a GCash checkout open for 4 hours, so a payment can arrive after our expiry. */
const LATE_WINDOW_MS = 4 * 60 * MINUTE + 15 * MINUTE;
const LATE_RECHECK_EVERY_MS = 15 * MINUTE;
/** The app's "check status" asks PayMongo at most this often per top-up. */
const STATUS_CHECK_THROTTLE_MS = 5_000;
/** Quick picks in the wallet (proposal: packs for 100, 200, 500 and 1,000, or any amount). */
const PACKS = [100, 200, 500, 1000];

export const createTopupSchema = z.object({ pesos: z.number().int('Enter whole pesos.') });
export const topupReferenceSchema = z.string().regex(/^TU-\d{8}-[A-Z0-9]{6}$/);

export interface TopupView {
  reference: string;
  pesos: number;
  honey: number;
  status: PaymentStatus;
  checkoutUrl?: string;
  expiresAt: string;
  createdAt: string;
  honeyAddedAt?: string;
  failureReason?: string;
}

export function toTopupView(p: PaymentDoc): TopupView {
  return {
    reference: p.reference,
    pesos: p.pesoCentavos / 100,
    honey: p.honey,
    status: p.status,
    // Only useful while GCash is still waiting.
    checkoutUrl: p.status === 'awaiting_gcash' ? (p.checkoutUrl ?? undefined) : undefined,
    expiresAt: p.expiresAt.toISOString(),
    createdAt: p.createdAt.toISOString(),
    honeyAddedAt: p.honeyAddedAt?.toISOString(),
    failureReason: p.failureReason ?? undefined,
  };
}

/** What the wallet screen needs to offer a top-up. */
export function topupOptions(deps: Deps) {
  const t = deps.config.business.topup;
  return {
    available: deps.paymongo !== null,
    honeyPer100Pesos: t.honeyPer100Pesos,
    minPesos: t.minPesos,
    maxPesos: t.maxPesos,
    stepPesos: t.stepPesos,
    packs: PACKS.filter((p) => p >= t.minPesos && p <= t.maxPesos && p % t.stepPesos === 0).map((pesos) => ({
      pesos,
      honey: quoteTopup(pesos, t).honey,
    })),
  };
}

export async function listPendingTopups(deps: Deps, userId: string): Promise<TopupView[]> {
  const rows = await Payment.find({ user: userId, status: 'awaiting_gcash', expiresAt: { $gt: deps.now() } })
    .sort({ createdAt: -1 })
    .lean();
  return rows.map(toTopupView);
}

const unavailable = () =>
  new AppError(503, 'topups_unavailable', 'GCash top-ups are not available right now. Please try again later.');

/** Starts a top-up: records it, then asks PayMongo for a GCash checkout the app opens. */
export async function createTopup(deps: Deps, userId: string, input: z.infer<typeof createTopupSchema>): Promise<TopupView> {
  const client = deps.paymongo;
  if (!client) throw unavailable();
  const quote = quoteTopup(input.pesos, deps.config.business.topup);
  const now = deps.now();

  const pending = await Payment.countDocuments({ user: userId, status: 'awaiting_gcash', expiresAt: { $gt: now } });
  if (pending >= MAX_PENDING) {
    throw conflict('too_many_pending_topups', 'You have top-ups still waiting for GCash. Finish one, or wait for it to expire.', {
      pending,
    });
  }

  const payment = await insertWithFreshReference(deps, {
    user: userId,
    pesoCentavos: quote.pesoCentavos,
    honey: quote.honey,
    status: 'awaiting_gcash',
    expiresAt: new Date(now.getTime() + deps.config.business.topup.expiryMinutes * MINUTE),
  });

  try {
    const checkout = await client.createGcashCheckout({
      amountCentavos: quote.pesoCentavos,
      description: `SkillHive Honey top-up ${payment.reference}`,
      reference: payment.reference,
      returnUrl: `${deps.config.server.publicBaseUrl}/pay/return?ref=${payment.reference}`,
    });
    const saved = await Payment.findOneAndUpdate(
      { _id: payment._id },
      {
        $set: {
          'paymongo.intentId': checkout.intentId,
          'paymongo.paymentMethodId': checkout.paymentMethodId,
          'paymongo.livemode': checkout.livemode,
          checkoutUrl: checkout.checkoutUrl,
        },
      },
      { returnDocument: 'after' },
    ).lean();
    return toTopupView(saved!);
  } catch (err) {
    deps.logger.error({ err: describeError(err), reference: payment.reference }, 'could not start a GCash checkout');
    await Payment.updateOne(
      { _id: payment._id, status: 'awaiting_gcash' },
      { $set: { status: 'failed', failedAt: deps.now(), failureReason: 'GCash checkout could not be started.' } },
    );
    throw new AppError(502, 'payment_provider_error', 'GCash checkout could not be started. Please try again in a moment.');
  }
}

async function insertWithFreshReference(deps: Deps, fields: Record<string, unknown>) {
  const day = localDate(deps.now(), deps.config.timezone).replaceAll('-', '');
  for (let attempt = 0; ; attempt++) {
    try {
      const [created] = await Payment.create([{ ...fields, reference: `TU-${day}-${randomCode(6)}` }]);
      return created!;
    } catch (err) {
      if (duplicateKeyField(err) !== 'reference' || attempt >= 4) throw err;
    }
  }
}

/** The user's top-up; while it's still waiting, PayMongo is asked first (the webhook may be late). */
export async function getTopup(deps: Deps, userId: string, reference: string): Promise<TopupView> {
  const ref = topupReferenceSchema.safeParse(reference);
  if (!ref.success) throw notFound('Top-up not found.');
  const payment = await Payment.findOne({ reference: ref.data, user: userId }).lean();
  if (!payment) throw notFound('Top-up not found.');

  const now = deps.now().getTime();
  const recentlyChecked = payment.lastCheckedAt && now - payment.lastCheckedAt.getTime() < STATUS_CHECK_THROTTLE_MS;
  if (payment.status === 'awaiting_gcash' && !recentlyChecked) {
    try {
      await checkTopup(deps, payment);
    } catch (err) {
      deps.logger.warn({ err: describeError(err), reference: payment.reference }, 'top-up status check failed');
    }
    return toTopupView((await Payment.findById(payment._id).lean())!);
  }
  return toTopupView(payment);
}

// ---------------------------------------------------------------------------------------------
// Settling: the one place Honey is added for a top-up

export interface PaidPayment {
  intentId: string;
  paymentId: string;
  amount: number;
  currency: string;
  livemode: boolean;
}

interface Settled {
  payment: PaymentDoc;
  wallet?: WalletState;
}

/**
 * Credits a paid top-up once (rule 4): only a top-up not yet `honey_added` moves to it, and the
 * ledger key `topup:<reference>` is unique. A late payment (after `expired` or `failed`) still
 * counts: the student paid. Returns null when there's nothing to do.
 */
async function creditPaidTopup(deps: Deps, session: ClientSession, paid: PaidPayment): Promise<Settled | null> {
  const payment = await Payment.findOne({ 'paymongo.intentId': paid.intentId }).session(session).lean();
  if (!payment) {
    deps.logger.warn({ intentId: paid.intentId }, 'PayMongo payment for an unknown intent; ignored');
    return null;
  }
  if (payment.status === 'honey_added') return null;
  if (paid.amount !== payment.pesoCentavos || paid.currency !== 'PHP' || paid.livemode !== (payment.paymongo?.livemode ?? paid.livemode)) {
    // Never credit on a mismatch; this needs a person to look at it.
    deps.logger.error(
      { reference: payment.reference, expected: payment.pesoCentavos, amount: paid.amount, currency: paid.currency, livemode: paid.livemode },
      'PayMongo payment does not match the top-up; Honey NOT added',
    );
    return null;
  }

  const updated = await Payment.findOneAndUpdate(
    { _id: payment._id, status: { $ne: 'honey_added' } },
    {
      $set: { status: 'honey_added', honeyAddedAt: deps.now(), 'paymongo.paymentId': paid.paymentId },
      $unset: { failedAt: 1, failureReason: 1 },
    },
    { session, returnDocument: 'after' },
  ).lean();
  if (!updated) return null;

  const wallet = await credit(
    session,
    {
      userId: payment.user,
      type: 'topup',
      key: `topup:${payment.reference}`,
      ref: { kind: 'payment', id: payment._id },
      note: `GCash top-up ₱${(payment.pesoCentavos / 100).toLocaleString('en-PH')} (${payment.reference})`,
    },
    payment.honey,
  );
  return { payment: updated, wallet };
}

/** A failed GCash attempt: only a top-up still waiting becomes `failed` (a paid one never does). */
async function markTopupFailed(session: ClientSession | null, filter: { intentId: string } | { id: Types.ObjectId }, reason: string, now: Date) {
  return Payment.findOneAndUpdate(
    { ...('intentId' in filter ? { 'paymongo.intentId': filter.intentId } : { _id: filter.id }), status: 'awaiting_gcash' },
    { $set: { status: 'failed', failedAt: now, failureReason: reason } },
    { session, returnDocument: 'after' },
  ).lean();
}

/** Tells the user's devices; call after the transaction commits. */
async function announce(deps: Deps, settled: Settled | null): Promise<void> {
  if (!settled) return;
  const { payment } = settled;
  const userId = String(payment.user);
  deps.realtime.toUser(userId, 'topup:updated', { topup: toTopupView(payment) });
  if (settled.wallet) deps.realtime.toUser(userId, 'wallet:updated', { wallet: settled.wallet });
  const pesos = (payment.pesoCentavos / 100).toLocaleString('en-PH');
  if (payment.status === 'honey_added' && settled.wallet) {
    await notify(deps, userId, {
      type: 'topup.credited',
      title: 'Honey added',
      body: `${payment.honey} Honey from your ₱${pesos} GCash top-up is in your wallet.`,
      data: { reference: payment.reference },
    });
  } else if (payment.status === 'failed') {
    await notify(deps, userId, {
      type: 'topup.failed',
      title: 'GCash payment didn’t go through',
      body: `Your ₱${pesos} top-up wasn’t paid, so nothing was charged. You can try again.`,
      data: { reference: payment.reference },
    });
  }
}

/** Asks PayMongo about one top-up and settles it if PayMongo has an answer. */
export async function checkTopup(deps: Deps, payment: Pick<PaymentDoc, '_id' | 'paymongo'>): Promise<PaymentStatus | null> {
  const client = deps.paymongo;
  const intentId = payment.paymongo?.intentId;
  if (!client || !intentId) return null;

  const intent = await client.getIntent(intentId);
  await Payment.updateOne({ _id: payment._id }, { $set: { lastCheckedAt: deps.now() } });

  const paid = intent.payments.find((p) => p.status === 'paid');
  if (paid) {
    const settled = await withTransaction((session) =>
      creditPaidTopup(deps, session, { intentId, paymentId: paid.id, amount: paid.amount, currency: paid.currency, livemode: intent.livemode }),
    );
    await announce(deps, settled);
    return 'honey_added';
  }
  if (gcashAttemptFailed(intent)) {
    const failed = await markTopupFailed(null, { intentId }, 'GCash payment was not completed.', deps.now());
    await announce(deps, failed ? { payment: failed } : null);
    return failed ? 'failed' : null;
  }
  return null;
}

/** After a failed (or abandoned and expired) GCash attempt, the intent goes back to waiting for a method. */
function gcashAttemptFailed(intent: PaymongoIntent): boolean {
  return intent.status === 'awaiting_payment_method' && (intent.hasPaymentError || intent.payments.some((p) => p.status === 'failed'));
}

// ---------------------------------------------------------------------------------------------
// Webhook

export const paymongoEventSchema = z.object({
  data: z.object({
    id: z.string().min(1),
    attributes: z.looseObject({
      type: z.string(),
      livemode: z.boolean(),
      data: z
        .object({
          id: z.string(),
          attributes: z.looseObject({
            amount: z.number(),
            currency: z.string(),
            status: z.string().optional(),
            payment_intent_id: z.string().nullish(),
          }),
        })
        .nullish(),
    }),
  }),
});
export type PaymongoEvent = z.infer<typeof paymongoEventSchema>;

export type EventOutcome = 'processed' | 'duplicate' | 'ignored';

/** Handles one verified webhook event, at most once per event ID. */
export async function handlePaymongoEvent(deps: Deps, event: PaymongoEvent): Promise<EventOutcome> {
  const { id: eventId, attributes } = event.data;
  const resource = attributes.data;
  const intentId = resource?.attributes.payment_intent_id;

  let settled: Settled | null = null;
  try {
    const outcome = await withTransaction(async (session): Promise<EventOutcome> => {
      settled = null;
      if (await WebhookEvent.exists({ provider: 'paymongo', eventId }).session(session)) return 'duplicate';
      await WebhookEvent.create([{ provider: 'paymongo', eventId, type: attributes.type, livemode: attributes.livemode }], { session });

      if (!resource || !intentId) return 'ignored';
      if (attributes.type === 'payment.paid') {
        settled = await creditPaidTopup(deps, session, {
          intentId,
          paymentId: resource.id,
          amount: resource.attributes.amount,
          currency: resource.attributes.currency,
          livemode: attributes.livemode,
        });
        return settled ? 'processed' : 'ignored';
      }
      if (attributes.type === 'payment.failed') {
        const failed = await markTopupFailed(session, { intentId }, 'GCash payment was not completed.', deps.now());
        settled = failed ? { payment: failed } : null;
        return failed ? 'processed' : 'ignored';
      }
      return 'ignored';
    });
    await announce(deps, settled);
    return outcome;
  } catch (err) {
    // The same event delivered twice at the same moment: the other delivery handled it.
    if (duplicateKeyField(err) === 'provider') return 'duplicate';
    throw err;
  }
}

// ---------------------------------------------------------------------------------------------
// Background job

export interface ReconcileResult {
  checked: number;
  expired: number;
  errors: number;
}

/**
 * Every minute: asks PayMongo about top-ups the webhook hasn't settled (rule 4, step 5), then
 * expires the ones still waiting after TOPUP_EXPIRY_MINUTES. Expired and failed ones are asked
 * about again for as long as GCash could still take the payment.
 */
export async function reconcileTopups(deps: Deps): Promise<ReconcileResult> {
  const now = deps.now().getTime();
  const result: ReconcileResult = { checked: 0, expired: 0, errors: 0 };
  const neverOrBefore = (ms: number) => ({ $or: [{ lastCheckedAt: null }, { lastCheckedAt: { $lte: new Date(now - ms) } }] });

  if (deps.paymongo) {
    const waiting = await Payment.find({
      status: 'awaiting_gcash',
      'paymongo.intentId': { $type: 'string' },
      createdAt: { $lte: new Date(now - RECONCILE_AFTER_MS) },
      ...neverOrBefore(RECHECK_EVERY_MS),
    })
      .sort({ createdAt: 1 })
      .limit(50)
      .lean();
    const late = await Payment.find({
      status: { $in: ['expired', 'failed'] },
      'paymongo.intentId': { $type: 'string' },
      createdAt: { $gte: new Date(now - LATE_WINDOW_MS) },
      ...neverOrBefore(LATE_RECHECK_EVERY_MS),
    })
      .sort({ createdAt: 1 })
      .limit(50)
      .lean();
    for (const payment of [...waiting, ...late]) {
      try {
        await checkTopup(deps, payment);
        result.checked += 1;
      } catch (err) {
        result.errors += 1;
        deps.logger.warn({ err: describeError(err), reference: payment.reference }, 'top-up reconcile check failed');
      }
    }
  }

  const due = await Payment.find({ status: 'awaiting_gcash', expiresAt: { $lte: new Date(now) } }).select({ _id: 1 }).lean();
  for (const { _id } of due) {
    const expired = await Payment.findOneAndUpdate(
      { _id, status: 'awaiting_gcash' },
      { $set: { status: 'expired' } },
      { returnDocument: 'after' },
    ).lean();
    if (expired) {
      result.expired += 1;
      await announce(deps, { payment: expired });
    }
  }
  return result;
}

/** Loggable without leaking anything: PayMongo errors carry codes, never the key. */
function describeError(err: unknown) {
  if (err instanceof PaymongoError) return { name: err.name, status: err.status, codes: err.codes, message: err.message };
  if (err instanceof Error) return { name: err.name, message: err.message };
  return { message: String(err) };
}
