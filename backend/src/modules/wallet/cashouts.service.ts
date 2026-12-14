import type { Types } from 'mongoose';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { withTransaction } from '../../db/connect.js';
import { badRequest, conflict, forbidden, notFound, unauthorized } from '../../lib/errors.js';
import { pageSchema, toPage, type Page } from '../../http/validate.js';
import { Cashout, type CashoutDoc, type CashoutStatus } from '../../models/cashout.js';
import { User } from '../../models/user.js';
import { recordAudit } from '../audit/audit.service.js';
import { verifyPassword } from '../auth/passwords.js';
import { incomingHoney } from '../bookings/bookings.service.js';
import { notify, notifyAdmins } from '../notifications/notifications.service.js';
import { cashoutCentavos, localDate, payoutDateFor } from './money.js';
import { getWallet, holdForCashout, releaseHold, type WalletState } from './wallet.service.js';

/**
 * Tutors turn earned Honey into pesos on GCash (BUILD_PLAN §7 rules 7 and 8): the request holds
 * the Honey; an admin sends the money on the payout Sunday and marks it paid, or rejects it and
 * the Honey goes back. Only earned Honey (`cashable`) can be cashed out (Q4).
 */

interface RequestContext {
  ip?: string;
  userAgent?: string;
}

/** "0917 555 0142", "+63 917 555 0142" and "639175550142" all become "09175550142". */
function normaliseMobile(value: string): string {
  const digits = value.replace(/[\s\-().]/g, '');
  if (/^\+?639\d{9}$/.test(digits)) return `0${digits.slice(digits.length - 10)}`;
  return digits;
}

export const gcashAccountSchema = z.object({
  number: z
    .string()
    .trim()
    .transform(normaliseMobile)
    .pipe(z.string().regex(/^09\d{9}$/, 'Enter the GCash mobile number, e.g. 0917 555 0142.')),
  name: z.string().trim().min(2, 'Enter the name on the GCash account.').max(80),
  /** Changing where payouts go needs the password, so a stolen session can't redirect them. */
  password: z.string().min(1, 'Enter your password to change where your payouts go.').max(200),
});

export const requestCashoutSchema = z.object({ honey: z.number().int('Enter whole Honey.').max(1_000_000) });
export const cashoutListSchema = pageSchema;

export const markPaidSchema = z.object({
  gcashReference: z.string().trim().min(4, 'Enter the GCash reference number.').max(60),
});
export const rejectCashoutSchema = z.object({ reason: z.string().trim().min(5, 'Say why, in a few words.').max(300) });

export interface CashoutView {
  id: string;
  honey: number;
  pesos: number;
  gcash: { number: string; name: string };
  payoutDate: string;
  status: CashoutStatus;
  gcashReference?: string;
  hasReceipt: boolean;
  /** The payout receipt the admin uploaded (the tutor's own copy on the public listener). */
  receiptUrl: string | null;
  paidAt?: string;
  rejectReason?: string;
  rejectedAt?: string;
  createdAt: string;
}

export function toCashoutView(c: CashoutDoc): CashoutView {
  return {
    id: String(c._id),
    honey: c.honey,
    pesos: c.pesoCentavos / 100,
    gcash: { number: c.gcash?.number ?? '', name: c.gcash?.name ?? '' },
    payoutDate: c.payoutDate,
    status: c.status,
    gcashReference: c.gcashReference ?? undefined,
    hasReceipt: Boolean(c.receiptPath),
    receiptUrl: c.receiptPath ? `/api/v1/cashouts/${String(c._id)}/receipt` : null,
    paidAt: c.paidAt?.toISOString(),
    rejectReason: c.rejectReason ?? undefined,
    rejectedAt: c.rejectedAt?.toISOString(),
    createdAt: c.createdAt.toISOString(),
  };
}

function rules(deps: Deps) {
  const { minHoney, centavosPerHoney, saturdayCutoff } = deps.config.business.cashout;
  return {
    minHoney,
    pesosPerHoney: centavosPerHoney / 100,
    saturdayCutoff,
    timezone: deps.config.timezone,
    /** When a request made right now would be paid. */
    payoutDateIfRequestedNow: payoutDateFor(deps.now(), deps.config.timezone, saturdayCutoff),
  };
}

export async function getCashoutAccount(deps: Deps, tutorId: string) {
  const tutor = await User.findById(tutorId).select({ 'tutorProfile.gcash': 1 }).lean();
  if (!tutor) throw unauthorized();
  const gcash = tutor.tutorProfile?.gcash;
  return {
    gcash: gcash?.number && gcash.name ? { number: gcash.number, name: gcash.name } : null,
    rules: rules(deps),
  };
}

export async function setCashoutAccount(deps: Deps, tutorId: string, input: z.infer<typeof gcashAccountSchema>, ctx: RequestContext = {}) {
  const tutor = await User.findById(tutorId).select('+passwordHash').lean();
  if (!tutor) throw unauthorized();
  if (!(await verifyPassword(input.password, tutor.passwordHash))) {
    throw badRequest('wrong_password', 'Your password is incorrect.');
  }
  await User.updateOne({ _id: tutorId }, { $set: { 'tutorProfile.gcash': { number: input.number, name: input.name } } });
  await recordAudit({
    actor: tutorId,
    action: 'cashout.account_changed',
    target: { kind: 'user', id: tutorId },
    // Enough to recognise the account in a dispute, without copying the whole number around.
    details: { numberEndsWith: input.number.slice(-4), name: input.name },
    ip: ctx.ip,
    userAgent: ctx.userAgent,
  });
  return getCashoutAccount(deps, tutorId);
}

/** Holds the Honey and queues the payout for the coming Sunday. */
export async function requestCashout(deps: Deps, tutorId: string, input: z.infer<typeof requestCashoutSchema>): Promise<CashoutView> {
  const { minHoney, saturdayCutoff } = deps.config.business.cashout;
  if (input.honey < minHoney) {
    throw badRequest('cashout_below_minimum', `Cash out at least ${minHoney} Honey.`, { minHoney });
  }
  const now = deps.now();
  const payoutDate = payoutDateFor(now, deps.config.timezone, saturdayCutoff);

  const { cashout, wallet } = await withTransaction(async (session) => {
    const tutor = await User.findOne({ _id: tutorId, status: 'active', roles: 'tutor' })
      .select({ 'tutorProfile.gcash': 1 })
      .session(session)
      .lean();
    if (!tutor) throw forbidden('Only tutors can cash out.');
    const gcash = tutor.tutorProfile?.gcash;
    if (!gcash?.number || !gcash.name) {
      throw conflict('gcash_account_missing', 'Add the GCash number your payouts should go to first.');
    }
    const [created] = await Cashout.create(
      [
        {
          tutor: tutorId,
          honey: input.honey,
          pesoCentavos: cashoutCentavos(input.honey, deps.config.business.cashout),
          gcash: { number: gcash.number, name: gcash.name },
          payoutDate,
          status: 'requested',
        },
      ],
      { session },
    );
    const after = await holdForCashout(
      session,
      {
        userId: tutorId,
        type: 'cashout_hold',
        key: `cashout:${String(created!._id)}:hold`,
        ref: { kind: 'cashout', id: created!._id },
        note: `Cash-out to GCash, paid ${payoutDate}`,
      },
      input.honey,
    );
    return { cashout: created!.toObject(), wallet: after };
  });

  const view = toCashoutView(cashout);
  deps.realtime.toUser(tutorId, 'wallet:updated', { wallet });
  deps.realtime.toAdmins('cashout:new', { cashout: { ...view, tutorId } });
  const tutor = await User.findById(tutorId).select({ fullName: 1 }).lean();
  await notifyAdmins(deps, {
    type: 'cashout.requested',
    title: 'New cash-out request',
    body: `${tutor?.fullName ?? 'A tutor'} asked for ₱${formatPesos(view.pesos)} (${view.honey} Honey), paid ${view.payoutDate}.`,
    data: { cashoutId: view.id },
  });
  return view;
}

export async function listCashouts(tutorId: string, query: z.infer<typeof cashoutListSchema>): Promise<Page<CashoutView>> {
  const rows = await Cashout.find({ tutor: tutorId })
    .sort({ createdAt: -1, _id: -1 })
    .skip((query.page - 1) * query.limit)
    .limit(query.limit + 1)
    .lean();
  return toPage(rows.map(toCashoutView), query);
}

/** "1,234.50" */
export const formatPesos = (pesos: number) => pesos.toLocaleString('en-PH', { minimumFractionDigits: 2, maximumFractionDigits: 2 });

/** The stored receipt of one of the tutor's own cash-outs, or 404. */
export async function ownReceiptPath(tutorId: string, cashoutId: Types.ObjectId): Promise<string> {
  const c = await Cashout.findOne({ _id: cashoutId, tutor: tutorId }).select({ receiptPath: 1 }).lean();
  if (!c?.receiptPath) throw notFound('Receipt not found.');
  return c.receiptPath;
}

/** Why a requested cash-out couldn't be changed. */
async function explainClosed(id: Types.ObjectId, today: string, forPayment: boolean): Promise<never> {
  const existing = await Cashout.findById(id).lean();
  if (!existing) throw notFound('Cash-out not found.');
  if (existing.status !== 'requested') throw conflict('cashout_closed', `This cash-out is already ${existing.status}.`);
  if (forPayment && existing.payoutDate > today) {
    throw conflict('before_payout_date', `This cash-out is paid on ${existing.payoutDate}.`, { payoutDate: existing.payoutDate });
  }
  throw conflict('cashout_changed', 'This cash-out just changed. Please reload it.');
}

/**
 * Admin: the pesos were sent (rule 8: from the payout date on). The held Honey leaves the wallet.
 * The receipt (a GCash screenshot) is saved by the admin route before this runs.
 */
export async function markCashoutPaid(
  deps: Deps,
  adminId: string,
  cashoutId: Types.ObjectId,
  input: z.infer<typeof markPaidSchema> & { receiptPath?: string },
  ctx: RequestContext = {},
): Promise<CashoutView> {
  const now = deps.now();
  const today = localDate(now, deps.config.timezone);
  const { cashout, wallet } = await withTransaction(async (session) => {
    const paid = await Cashout.findOneAndUpdate(
      { _id: cashoutId, status: 'requested', payoutDate: { $lte: today } },
      { $set: { status: 'paid', paidAt: now, paidBy: adminId, gcashReference: input.gcashReference, receiptPath: input.receiptPath } },
      { session, returnDocument: 'after' },
    ).lean();
    if (!paid) return explainClosed(cashoutId, today, true);
    const after = await releaseHold(
      session,
      {
        userId: paid.tutor,
        type: 'cashout_paid',
        key: `cashout:${String(paid._id)}:paid`,
        ref: { kind: 'cashout', id: paid._id },
        note: `Paid to GCash ending ${paid.gcash?.number.slice(-4) ?? '????'} (ref ${input.gcashReference})`,
        admin: adminId,
      },
      paid.honey,
      'paid',
    );
    await recordAudit(
      { actor: adminId, action: 'cashout.paid', target: { kind: 'cashout', id: paid._id }, details: { honey: paid.honey, gcashReference: input.gcashReference }, ...ctx },
      session,
    );
    return { cashout: paid, wallet: after };
  });
  await announce(deps, cashout, wallet);
  return toCashoutView(cashout);
}

/** Admin: the cash-out won't be paid; the Honey goes back to the tutor, still cashable. */
export async function rejectCashout(
  deps: Deps,
  adminId: string,
  cashoutId: Types.ObjectId,
  input: z.infer<typeof rejectCashoutSchema>,
  ctx: RequestContext = {},
): Promise<CashoutView> {
  const now = deps.now();
  const { cashout, wallet } = await withTransaction(async (session) => {
    const rejected = await Cashout.findOneAndUpdate(
      { _id: cashoutId, status: 'requested' },
      { $set: { status: 'rejected', rejectedAt: now, rejectedBy: adminId, rejectReason: input.reason } },
      { session, returnDocument: 'after' },
    ).lean();
    if (!rejected) return explainClosed(cashoutId, localDate(now, deps.config.timezone), false);
    const after = await releaseHold(
      session,
      {
        userId: rejected.tutor,
        type: 'cashout_returned',
        key: `cashout:${String(rejected._id)}:returned`,
        ref: { kind: 'cashout', id: rejected._id },
        note: `Cash-out not paid: ${input.reason}`,
        admin: adminId,
      },
      rejected.honey,
      'returned',
    );
    await recordAudit(
      { actor: adminId, action: 'cashout.rejected', target: { kind: 'cashout', id: rejected._id }, details: { honey: rejected.honey, reason: input.reason }, ...ctx },
      session,
    );
    return { cashout: rejected, wallet: after };
  });
  await announce(deps, cashout, wallet);
  return toCashoutView(cashout);
}

async function announce(deps: Deps, cashout: CashoutDoc, wallet: WalletState): Promise<void> {
  const tutorId = String(cashout.tutor);
  deps.realtime.toUser(tutorId, 'cashout:updated', { cashout: toCashoutView(cashout) });
  deps.realtime.toUser(tutorId, 'wallet:updated', { wallet });
  const pesos = formatPesos(cashout.pesoCentavos / 100);
  if (cashout.status === 'paid') {
    await notify(deps, tutorId, {
      type: 'cashout.paid',
      title: 'Cash-out sent',
      body: `₱${pesos} was sent to your GCash${cashout.gcashReference ? ` (reference ${cashout.gcashReference})` : ''}.`,
      data: { cashoutId: String(cashout._id) },
    });
  } else if (cashout.status === 'rejected') {
    await notify(deps, tutorId, {
      type: 'cashout.rejected',
      title: 'Cash-out not sent',
      body: `Your ${cashout.honey} Honey cash-out was turned down${cashout.rejectReason ? `: ${cashout.rejectReason}` : ''}. The Honey is back in your wallet.`,
      data: { cashoutId: String(cashout._id) },
    });
  }
}

/** The tutor home's money card. */
export async function tutorSummary(deps: Deps, tutorId: string) {
  const wallet = await getWallet(tutorId);
  const open = await Cashout.find({ tutor: tutorId, status: 'requested' }).sort({ payoutDate: 1 }).lean();
  const next = open[0];
  const onNextDate = next ? open.filter((c) => c.payoutDate === next.payoutDate) : [];
  const cashoutRules = rules(deps);
  const tutor = await User.findById(tutorId).select({ 'tutorProfile.followerCount': 1 }).lean();
  return {
    wallet,
    // Shown in Your hive, and in "your followers will be told" when opening times (FEED_PLAN).
    followerCount: tutor?.tutorProfile?.followerCount ?? 0,
    // Honey learners paid for upcoming sessions, held until each one is completed.
    incomingHoney: await incomingHoney(tutorId),
    nextPayout: next
      ? {
          date: next.payoutDate,
          honey: onNextDate.reduce((sum, c) => sum + c.honey, 0),
          pesos: onNextDate.reduce((sum, c) => sum + c.pesoCentavos, 0) / 100,
        }
      : null,
    pendingCashouts: { count: open.length, honey: open.reduce((sum, c) => sum + c.honey, 0) },
    cashout: { ...cashoutRules, canRequest: wallet.cashable >= cashoutRules.minHoney },
  };
}
