import type { ClientSession, Types } from 'mongoose';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { withTransaction } from '../../db/connect.js';
import { duplicateKeyField } from '../../db/errors.js';
import { randomId } from '../../lib/crypto.js';
import { AppError, conflict, notFound } from '../../lib/errors.js';
import { toPage, type Page, type PageQuery } from '../../http/validate.js';
import { HoneyTransaction, type HoneyTransactionDoc, type HoneyTxType } from '../../models/honey-transaction.js';
import { User } from '../../models/user.js';
import { recordAudit } from '../audit/audit.service.js';
import { notify } from '../notifications/notifications.service.js';

/**
 * The only code that changes Honey balances (BUILD_PLAN §7 rule 2). A wallet has three parts:
 * - balance: Honey the user can spend;
 * - cashable: the part of the balance that was earned by tutoring, so it may be cashed out (Q4);
 * - cashoutHeld: Honey set aside for a pending cash-out (not spendable).
 * Always 0 ≤ cashable ≤ balance. Spending uses Honey that wasn't earned first.
 *
 * Every function here runs inside the caller's transaction: it reads the wallet, works out the
 * new one, writes it only if the wallet is still what it read, and adds a ledger line. Emit
 * `wallet:updated` after the transaction commits, not inside it.
 */

export interface WalletState {
  balance: number;
  cashable: number;
  cashoutHeld: number;
}

export interface Movement {
  userId: Types.ObjectId | string;
  type: HoneyTxType;
  /** Unique per real-world event, e.g. "topup:TU-20261204-7KQ2XM". */
  key: string;
  ref?: { kind: string; id: Types.ObjectId | string };
  note?: string;
  admin?: Types.ObjectId | string;
}

export const notEnoughHoney = (need: number, balance: number) =>
  new AppError(402, 'not_enough_honey', `You need ${need} more Honey.`, { need, balance });

type Change = (wallet: WalletState) => WalletState;

const walletOf = (user: { wallet?: Partial<WalletState> | null }): WalletState => ({
  balance: user.wallet?.balance ?? 0,
  cashable: user.wallet?.cashable ?? 0,
  cashoutHeld: user.wallet?.cashoutHeld ?? 0,
});

function assertWhole(honey: number): void {
  if (!Number.isInteger(honey) || honey <= 0) throw new Error(`Honey amounts are whole and positive, got ${honey}`);
}

async function move(session: ClientSession, m: Movement, change: Change): Promise<WalletState> {
  const user = await User.findById(m.userId).select({ wallet: 1 }).session(session).lean();
  if (!user) throw notFound('Account not found.');
  const before = walletOf(user);
  const after = change(before);

  // Written only if the wallet is still what was read. Inside a transaction a concurrent change
  // already aborts this one (and it is retried); the filter keeps that true even if it weren't.
  const res = await User.updateOne(
    {
      _id: m.userId,
      'wallet.balance': before.balance,
      'wallet.cashable': before.cashable,
      'wallet.cashoutHeld': before.cashoutHeld,
    },
    { $set: { 'wallet.balance': after.balance, 'wallet.cashable': after.cashable, 'wallet.cashoutHeld': after.cashoutHeld } },
    { session },
  );
  if (res.matchedCount === 0) throw conflict('wallet_changed', 'Your Honey balance just changed. Please try again.');

  try {
    await HoneyTransaction.create(
      [
        {
          user: m.userId,
          type: m.type,
          amount: after.balance - before.balance,
          cashableDelta: after.cashable - before.cashable,
          heldDelta: after.cashoutHeld - before.cashoutHeld,
          balanceAfter: after.balance,
          cashableAfter: after.cashable,
          heldAfter: after.cashoutHeld,
          ref: m.ref,
          idempotencyKey: m.key,
          note: m.note,
          admin: m.admin,
        },
      ],
      { session },
    );
  } catch (err) {
    if (duplicateKeyField(err) === 'idempotencyKey') throw conflict('already_applied', 'This Honey change was already made.');
    throw err;
  }
  return after;
}

/** Adds Honey. `cashable` marks it as earned (tutoring income), so it can be cashed out. */
export function credit(session: ClientSession, m: Movement, honey: number, opts: { cashable?: boolean } = {}) {
  assertWhole(honey);
  return move(session, m, (w) => ({
    ...w,
    balance: w.balance + honey,
    cashable: w.cashable + (opts.cashable ? honey : 0),
  }));
}

/** Takes Honey, using Honey that wasn't earned first (Q4). Fails with `not_enough_honey`. */
export function debit(session: ClientSession, m: Movement, honey: number) {
  assertWhole(honey);
  return move(session, m, (w) => {
    if (w.balance < honey) throw notEnoughHoney(honey - w.balance, w.balance);
    const balance = w.balance - honey;
    return { ...w, balance, cashable: Math.min(w.cashable, balance) };
  });
}

/** Sets earned Honey aside for a cash-out request. */
export function holdForCashout(session: ClientSession, m: Movement, honey: number) {
  assertWhole(honey);
  return move(session, m, (w) => {
    if (w.cashable < honey) {
      throw new AppError(402, 'not_enough_cashable', `You can cash out up to ${w.cashable} Honey.`, { cashable: w.cashable });
    }
    return { balance: w.balance - honey, cashable: w.cashable - honey, cashoutHeld: w.cashoutHeld + honey };
  });
}

/** Ends a hold: `paid` (the pesos were sent, the Honey leaves) or `returned` (back to the wallet, still cashable). */
export function releaseHold(session: ClientSession, m: Movement, honey: number, outcome: 'paid' | 'returned') {
  assertWhole(honey);
  return move(session, m, (w) => {
    if (w.cashoutHeld < honey) throw new Error(`Held Honey (${w.cashoutHeld}) is less than the cash-out (${honey})`);
    const back = outcome === 'returned' ? honey : 0;
    return { balance: w.balance + back, cashable: w.cashable + back, cashoutHeld: w.cashoutHeld - honey };
  });
}

// ---------------------------------------------------------------------------------------------
// Reading

export async function getWallet(userId: Types.ObjectId | string): Promise<WalletState> {
  const user = await User.findById(userId).select({ wallet: 1 }).lean();
  if (!user) throw notFound('Account not found.');
  return walletOf(user);
}

export interface HoneyTxView {
  id: string;
  type: HoneyTxType;
  amount: number;
  balanceAfter: number;
  cashableDelta?: number;
  heldDelta?: number;
  ref?: { kind: string; id: string };
  note?: string;
  createdAt: string;
}

export function toTxView(t: HoneyTransactionDoc): HoneyTxView {
  return {
    id: String(t._id),
    type: t.type,
    amount: t.amount,
    balanceAfter: t.balanceAfter,
    cashableDelta: t.cashableDelta || undefined,
    heldDelta: t.heldDelta || undefined,
    ref: t.ref?.kind && t.ref.id ? { kind: t.ref.kind, id: String(t.ref.id) } : undefined,
    note: t.note ?? undefined,
    createdAt: t.createdAt.toISOString(),
  };
}

/** The user's Honey history, newest first. */
export async function listTransactions(userId: string, query: PageQuery): Promise<Page<HoneyTxView>> {
  const rows = await HoneyTransaction.find({ user: userId })
    .sort({ createdAt: -1, _id: -1 })
    .skip((query.page - 1) * query.limit)
    .limit(query.limit + 1)
    .lean();
  return toPage(rows.map(toTxView), query);
}

// ---------------------------------------------------------------------------------------------
// Admin tools (routes: POST /admin/users/:id/honey-adjust and GET /admin/ledger-audit)

export const adjustHoneySchema = z.object({
  userId: z.string(),
  /** + adds, − takes away. */
  honey: z
    .number()
    .int()
    .refine((n) => n !== 0, 'Enter an amount other than 0.')
    .refine((n) => Math.abs(n) <= 100_000, 'That is more than one adjustment should move.'),
  reason: z.string().trim().min(5, 'Say why, in a few words.').max(300),
  /** For an added amount: counts as earned, so the tutor can cash it out. */
  cashable: z.boolean().default(false),
});

/** Corrects a balance (rule 9): needs a reason; writes a ledger line and an audit log. */
export async function adjustHoney(
  deps: Deps,
  adminId: string,
  input: z.infer<typeof adjustHoneySchema>,
  ctx: { ip?: string; userAgent?: string } = {},
): Promise<WalletState> {
  // Each adjustment is its own event: a new key every time.
  const m: Movement = { userId: input.userId, type: 'admin_adjust', key: `adjust:${randomId()}`, note: input.reason, admin: adminId };
  const wallet = await withTransaction(async (session) => {
    const before = walletOf((await User.findById(input.userId).select({ wallet: 1 }).session(session).lean()) ?? {});
    const after =
      input.honey > 0
        ? await credit(session, m, input.honey, { cashable: input.cashable })
        : await debit(session, m, -input.honey);
    await recordAudit(
      {
        actor: adminId,
        action: 'wallet.adjusted',
        target: { kind: 'user', id: input.userId },
        details: { honey: input.honey, reason: input.reason, before, after },
        ip: ctx.ip,
        userAgent: ctx.userAgent,
      },
      session,
    );
    return after;
  });
  deps.realtime.toUser(input.userId, 'wallet:updated', { wallet });
  const amount = Math.abs(input.honey);
  await notify(deps, input.userId, {
    type: 'wallet.adjusted',
    title: input.honey > 0 ? `+${amount} Honey from SkillHive` : `${amount} Honey taken off by SkillHive`,
    body: `Balance correction: ${input.reason}`,
    data: { balance: wallet.balance },
  });
  return wallet;
}

export interface LedgerDrift {
  userId: string;
  wallet: WalletState;
  ledger: WalletState;
}

/**
 * Rebuilds every wallet from its ledger lines and lists the ones that differ (rule 10). Run
 * nightly; any drift means something changed a balance without going through this file.
 */
export async function auditLedger(): Promise<{ checkedUsers: number; drift: LedgerDrift[] }> {
  const sums = await HoneyTransaction.aggregate<{ _id: Types.ObjectId; balance: number; cashable: number; held: number }>([
    { $group: { _id: '$user', balance: { $sum: '$amount' }, cashable: { $sum: '$cashableDelta' }, held: { $sum: '$heldDelta' } } },
  ]);
  const ledger = new Map(sums.map((s) => [String(s._id), { balance: s.balance, cashable: s.cashable, cashoutHeld: s.held }]));

  const drift: LedgerDrift[] = [];
  let checkedUsers = 0;
  const users = User.find({
    $or: [
      { _id: { $in: sums.map((s) => s._id) } },
      { 'wallet.balance': { $ne: 0 } },
      { 'wallet.cashable': { $ne: 0 } },
      { 'wallet.cashoutHeld': { $ne: 0 } },
    ],
  })
    .select({ wallet: 1 })
    .lean()
    .cursor();
  for await (const user of users) {
    checkedUsers += 1;
    const wallet = walletOf(user);
    const expected = ledger.get(String(user._id)) ?? { balance: 0, cashable: 0, cashoutHeld: 0 };
    if (wallet.balance !== expected.balance || wallet.cashable !== expected.cashable || wallet.cashoutHeld !== expected.cashoutHeld) {
      drift.push({ userId: String(user._id), wallet, ledger: expected });
    }
  }
  return { checkedUsers, drift };
}
