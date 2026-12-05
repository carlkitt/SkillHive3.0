import type { Types } from 'mongoose';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { AppError, notFound } from '../../lib/errors.js';
import { escapeRegex } from '../../lib/text.js';
import { objectIdSchema, pageSchema, toPage, type Page } from '../../http/validate.js';
import { Cashout, CASHOUT_STATUSES, type CashoutDoc } from '../../models/cashout.js';
import { Notification } from '../../models/notification.js';
import { Payment, PAYMENT_STATUSES, type PaymentDoc } from '../../models/payment.js';
import { User } from '../../models/user.js';
import type { AdminContext } from '../admin/context.js';
import { dateRangeSchema, resolveRange } from '../admin/range.js';
import { recordAudit } from '../audit/audit.service.js';
import { IMAGE_PRESETS } from '../files/storage.js';
import { notifyAdmins } from '../notifications/notifications.service.js';
import type { markPaidSchema, rejectCashoutSchema} from './cashouts.service.js';
import { formatPesos, markCashoutPaid, rejectCashout, toCashoutView, type CashoutView } from './cashouts.service.js';
import { localDate } from './money.js';
import { checkTopup, toTopupView, topupReferenceSchema, type TopupView } from './topups.service.js';

/** The admin app's Top-ups and Cash-outs pages, and the Sunday payout reminder. */

interface PersonRef {
  id: string;
  username: string;
  fullName: string;
}

async function peopleById(ids: Types.ObjectId[]): Promise<Map<string, PersonRef>> {
  const rows = await User.find({ _id: { $in: ids } }).select({ username: 1, fullName: 1 }).lean();
  return new Map(rows.map((u) => [String(u._id), { id: String(u._id), username: u.username, fullName: u.fullName }]));
}

const unknownPerson = (id: Types.ObjectId): PersonRef => ({ id: String(id), username: '', fullName: 'Deleted account' });

// ---------------------------------------------------------------------------------------------
// Top-ups

export const adminTopupListSchema = pageSchema.extend(dateRangeSchema.shape).extend({
  status: z.enum(PAYMENT_STATUSES).optional(),
  /** A reference ("TU-…"), or part of a name or username. */
  q: z.string().trim().max(100).optional(),
  userId: objectIdSchema.optional(),
});

export interface AdminTopupView extends TopupView {
  user: PersonRef;
  paymongo: { intentId?: string; paymentId?: string; livemode?: boolean };
  lastCheckedAt?: string;
  failedAt?: string;
}

function toAdminTopupView(p: PaymentDoc, people: Map<string, PersonRef>): AdminTopupView {
  return {
    ...toTopupView(p),
    checkoutUrl: undefined,
    user: people.get(String(p.user)) ?? unknownPerson(p.user),
    paymongo: {
      intentId: p.paymongo?.intentId ?? undefined,
      paymentId: p.paymongo?.paymentId ?? undefined,
      livemode: p.paymongo?.livemode ?? undefined,
    },
    lastCheckedAt: p.lastCheckedAt?.toISOString(),
    failedAt: p.failedAt?.toISOString(),
  };
}

export async function listAdminTopups(
  deps: Deps,
  query: z.infer<typeof adminTopupListSchema>,
): Promise<Page<AdminTopupView> & { totals: { count: number; pesos: number; honey: number } }> {
  const filter: Record<string, unknown> = {};
  if (query.from || query.to) {
    const range = resolveRange(deps, query);
    filter['createdAt'] = { $gte: range.start, $lt: range.end };
  }
  if (query.status) filter['status'] = query.status;
  if (query.userId) filter['user'] = query.userId;
  if (query.q) {
    const ref = query.q.toUpperCase();
    if (topupReferenceSchema.safeParse(ref).success) {
      filter['reference'] = ref;
    } else {
      const text = { $regex: escapeRegex(query.q), $options: 'i' };
      const users = await User.find({ $or: [{ fullName: text }, { username: text }] }).select({ _id: 1 }).limit(200).lean();
      filter['user'] = { $in: users.map((u) => u._id) };
    }
  }
  const [rows, totals] = await Promise.all([
    Payment.find(filter)
      .sort({ createdAt: -1, _id: -1 })
      .skip((query.page - 1) * query.limit)
      .limit(query.limit + 1)
      .lean(),
    Payment.aggregate<{ count: number; centavos: number; honey: number }>([
      { $match: filter },
      { $group: { _id: null, count: { $sum: 1 }, centavos: { $sum: '$pesoCentavos' }, honey: { $sum: '$honey' } } },
    ]),
  ]);
  const people = await peopleById(rows.map((p) => p.user));
  const t = totals[0];
  return {
    ...toPage(
      rows.map((p) => toAdminTopupView(p, people)),
      query,
    ),
    totals: { count: t?.count ?? 0, pesos: (t?.centavos ?? 0) / 100, honey: t?.honey ?? 0 },
  };
}

async function topupByReference(reference: string): Promise<PaymentDoc> {
  const ref = topupReferenceSchema.safeParse(reference.toUpperCase());
  const payment = ref.success ? await Payment.findOne({ reference: ref.data }).lean() : null;
  if (!payment) throw notFound('Top-up not found.');
  return payment;
}

export async function getAdminTopup(reference: string): Promise<AdminTopupView> {
  const payment = await topupByReference(reference);
  return toAdminTopupView(payment, await peopleById([payment.user]));
}

/**
 * "Check with PayMongo" for one top-up (a student says they paid): settles it now if PayMongo
 * has the payment. Adds Honey only through the same one door as the webhook, so never twice.
 */
export async function recheckTopup(deps: Deps, reference: string, ctx: AdminContext): Promise<AdminTopupView> {
  if (!deps.paymongo) throw new AppError(503, 'topups_unavailable', 'PayMongo is not set up on this server.');
  const payment = await topupByReference(reference);
  if (!payment.paymongo?.intentId) throw new AppError(409, 'no_paymongo_checkout', 'This top-up never reached PayMongo, so there is nothing to check.');
  let outcome: string | null;
  try {
    outcome = await checkTopup(deps, payment);
  } catch (err) {
    deps.logger.warn({ err, reference: payment.reference }, 'admin top-up check failed');
    throw new AppError(502, 'payment_provider_error', 'PayMongo could not be reached. Try again in a moment.');
  }
  await recordAudit({
    actor: ctx.adminId,
    actorRoles: ['admin'],
    action: 'topup.rechecked',
    target: { kind: 'payment', id: payment._id },
    details: { reference: payment.reference, before: payment.status, outcome: outcome ?? 'no_change' },
    ...ctx.meta,
  });
  return getAdminTopup(payment.reference);
}

// ---------------------------------------------------------------------------------------------
// Cash-outs

export const adminCashoutListSchema = pageSchema.extend({
  status: z.enum([...CASHOUT_STATUSES, 'all']).default('requested'),
  /** due: payable today or earlier · overdue: payout date already passed, still unpaid. */
  when: z.enum(['any', 'due', 'overdue']).default('any'),
  payoutDate: z
    .string()
    .regex(/^\d{4}-\d{2}-\d{2}$/)
    .optional(),
  tutorId: objectIdSchema.optional(),
});

export interface AdminCashoutView extends CashoutView {
  tutor: PersonRef;
  /** Opens on the admin listener. */
  receiptUrl: string | null;
  /** The payout date has come (it can be marked paid). */
  due: boolean;
  /** The payout date has passed and it still isn't paid. */
  overdue: boolean;
  paidBy?: string;
  rejectedBy?: string;
}

function toAdminCashoutView(c: CashoutDoc, people: Map<string, PersonRef>, today: string): AdminCashoutView {
  const requested = c.status === 'requested';
  return {
    ...toCashoutView(c),
    tutor: people.get(String(c.tutor)) ?? unknownPerson(c.tutor),
    receiptUrl: c.receiptPath ? `/api/v1/files/${c.receiptPath}` : null,
    due: requested && c.payoutDate <= today,
    overdue: requested && c.payoutDate < today,
    paidBy: c.paidBy ? String(c.paidBy) : undefined,
    rejectedBy: c.rejectedBy ? String(c.rejectedBy) : undefined,
  };
}

const todayIn = (deps: Deps) => localDate(deps.now(), deps.config.timezone);

export async function listAdminCashouts(deps: Deps, query: z.infer<typeof adminCashoutListSchema>): Promise<Page<AdminCashoutView>> {
  const today = todayIn(deps);
  const filter: Record<string, unknown> = {};
  if (query.status !== 'all') filter['status'] = query.status;
  if (query.tutorId) filter['tutor'] = query.tutorId;
  if (query.when !== 'any') {
    filter['status'] = 'requested';
    filter['payoutDate'] = query.when === 'due' ? { $lte: today } : { $lt: today };
  } else if (query.payoutDate) {
    filter['payoutDate'] = query.payoutDate;
  }
  // Open requests in the order they're paid; closed ones newest first.
  const sort: Record<string, 1 | -1> = filter['status'] === 'requested' ? { payoutDate: 1, createdAt: 1 } : { updatedAt: -1 };
  const rows = await Cashout.find(filter)
    .sort({ ...sort, _id: 1 })
    .skip((query.page - 1) * query.limit)
    .limit(query.limit + 1)
    .lean();
  const people = await peopleById(rows.map((c) => c.tutor));
  return toPage(
    rows.map((c) => toAdminCashoutView(c, people, today)),
    query,
  );
}

export async function getAdminCashout(deps: Deps, id: Types.ObjectId): Promise<AdminCashoutView> {
  const c = await Cashout.findById(id).lean();
  if (!c) throw notFound('Cash-out not found.');
  return toAdminCashoutView(c, await peopleById([c.tutor]), todayIn(deps));
}

interface Bucket {
  count: number;
  honey: number;
  pesos: number;
}

export interface CashoutSummary {
  today: string;
  /** Payable now (payout date today or earlier). */
  due: Bucket;
  overdue: Bucket;
  /** Open requests per payout date, soonest first. */
  byPayoutDate: (Bucket & { payoutDate: string })[];
}

/** The red count and the payout-day totals. */
export async function cashoutSummary(deps: Deps): Promise<CashoutSummary> {
  const today = todayIn(deps);
  const rows = await Cashout.aggregate<{ _id: string; count: number; honey: number; centavos: number }>([
    { $match: { status: 'requested' } },
    { $group: { _id: '$payoutDate', count: { $sum: 1 }, honey: { $sum: '$honey' }, centavos: { $sum: '$pesoCentavos' } } },
    { $sort: { _id: 1 } },
  ]);
  const bucket = (filter: (date: string) => boolean): Bucket => {
    const picked = rows.filter((r) => filter(r._id));
    return {
      count: picked.reduce((s, r) => s + r.count, 0),
      honey: picked.reduce((s, r) => s + r.honey, 0),
      pesos: picked.reduce((s, r) => s + r.centavos, 0) / 100,
    };
  };
  return {
    today,
    due: bucket((d) => d <= today),
    overdue: bucket((d) => d < today),
    byPayoutDate: rows.map((r) => ({ payoutDate: r._id, count: r.count, honey: r.honey, pesos: r.centavos / 100 })),
  };
}

/** Mark paid from the admin app: multipart with the GCash reference and, ideally, the receipt screenshot. */
export async function adminMarkPaid(
  deps: Deps,
  id: Types.ObjectId,
  input: z.infer<typeof markPaidSchema>,
  receipt: Buffer | undefined,
  ctx: AdminContext,
): Promise<AdminCashoutView> {
  const receiptPath = receipt ? await deps.storage.saveImage(receipt, IMAGE_PRESETS.receipt) : undefined;
  try {
    await markCashoutPaid(deps, ctx.adminId, id, { ...input, receiptPath }, ctx.meta);
  } catch (err) {
    await deps.storage.remove(receiptPath);
    throw err;
  }
  deps.realtime.toAdmins('cashout:updated', { id: String(id), status: 'paid' });
  return getAdminCashout(deps, id);
}

export async function adminRejectCashout(
  deps: Deps,
  id: Types.ObjectId,
  input: z.infer<typeof rejectCashoutSchema>,
  ctx: AdminContext,
): Promise<AdminCashoutView> {
  await rejectCashout(deps, ctx.adminId, id, input, ctx.meta);
  deps.realtime.toAdmins('cashout:updated', { id: String(id), status: 'rejected' });
  return getAdminCashout(deps, id);
}

/**
 * Sunday 07:00 (job): tells every admin what to send today: how many cash-outs, the total
 * pesos, and who is waiting longest. Silent when nothing is due.
 */
export async function sendCashoutSummary(deps: Deps): Promise<CashoutSummary & { sent: boolean }> {
  const summary = await cashoutSummary(deps);
  // Once a day, even if the server restarts on a Sunday morning.
  if (summary.due.count === 0 || (await Notification.exists({ type: 'cashout.summary', 'data.date': summary.today }))) {
    return { ...summary, sent: false };
  }
  const due = await Cashout.find({ status: 'requested', payoutDate: { $lte: summary.today } })
    .sort({ payoutDate: 1, createdAt: 1 })
    .limit(5)
    .lean();
  const people = await peopleById(due.map((c) => c.tutor));
  const list = due.map((c) => `${people.get(String(c.tutor))?.fullName ?? 'Deleted account'} ₱${formatPesos(c.pesoCentavos / 100)}`).join(', ');
  const more = summary.due.count > due.length ? ` and ${summary.due.count - due.length} more` : '';
  const overdue = summary.overdue.count > 0 ? ` ${summary.overdue.count} of them are overdue.` : '';
  await notifyAdmins(deps, {
    type: 'cashout.summary',
    title: `Payout day: ${summary.due.count} cash-out${summary.due.count === 1 ? '' : 's'}, ₱${formatPesos(summary.due.pesos)}`,
    body: `Send today: ${list}${more}.${overdue}`,
    data: { count: summary.due.count, pesos: summary.due.pesos, date: summary.today },
  });
  return { ...summary, sent: true };
}
