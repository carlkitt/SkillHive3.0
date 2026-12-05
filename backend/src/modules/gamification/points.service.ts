import type { ClientSession, Types } from 'mongoose';
import type { Deps } from '../../deps.js';
import { AppError, notFound } from '../../lib/errors.js';
import { toPage, type Page, type PageQuery } from '../../http/validate.js';
import { PointsEntry, type PointsEntryDoc, type PointsReason } from '../../models/points-entry.js';
import { ShopItem } from '../../models/shop-item.js';
import { User } from '../../models/user.js';
import { notify } from '../notifications/notifications.service.js';
import { seatLimitFor } from '../tutor/rules.js';
import { levelFor } from './levels.js';

/**
 * The one door for points (like the wallet service for Honey): every change runs inside the
 * caller's transaction, can't take the balance below 0, and writes a pointsLedger line with a
 * unique key. XP only grows, and the level follows it.
 */

export interface PointsMovement {
  userId: string | Types.ObjectId;
  /** Positive to earn, negative to spend. */
  delta: number;
  reason: PointsReason;
  /** Unique per movement, e.g. "mission:<progressId>"; a repeat fails the transaction. */
  key: string;
  ref?: { kind: string; id: Types.ObjectId };
  note?: string;
  /**
   * Reverses an earlier gain that should never have happened (an undone sign-up's referral),
   * so `pointsEarned` falls back as well. Spending never lowers it.
   */
  takeBack?: boolean;
}

export function notEnoughPoints(need: number, points: number): AppError {
  return new AppError(402, 'not_enough_points', `You need ${need} more points.`, { need, points });
}

export async function changePoints(session: ClientSession, m: PointsMovement): Promise<{ points: number; pointsEarned: number }> {
  const takeBack = m.takeBack === true && m.delta < 0;
  const user = await User.findOneAndUpdate(
    {
      _id: m.userId,
      ...(m.delta < 0 ? { points: { $gte: -m.delta } } : {}),
      ...(takeBack ? { pointsEarned: { $gte: -m.delta } } : {}),
    },
    { $inc: { points: m.delta, pointsEarned: takeBack ? m.delta : Math.max(0, m.delta) } },
    { session, returnDocument: 'after', projection: { points: 1, pointsEarned: 1 } },
  ).lean();
  if (!user) {
    const current = await User.findById(m.userId).select({ points: 1 }).session(session).lean();
    if (!current) throw notFound('User not found.');
    throw notEnoughPoints(-m.delta - current.points, current.points);
  }
  await PointsEntry.create(
    [
      {
        user: m.userId,
        delta: m.delta,
        reason: m.reason,
        ref: m.ref,
        note: m.note,
        balanceAfter: user.points,
        idempotencyKey: m.key,
      },
    ],
    { session },
  );
  return { points: user.points, pointsEarned: user.pointsEarned };
}

export interface LevelUp {
  userId: string;
  from: number;
  to: number;
}

/** Adds XP inside the caller's transaction; returns the level-up, if this crossed a threshold. */
export async function addXp(
  deps: Deps,
  session: ClientSession,
  userId: string | Types.ObjectId,
  xp: number,
): Promise<{ xp: number; level: number; levelUp: LevelUp | null }> {
  const user = await User.findOneAndUpdate(
    { _id: userId },
    { $inc: { xp } },
    { session, returnDocument: 'after', projection: { xp: 1, level: 1 } },
  ).lean();
  if (!user) throw notFound('User not found.');
  const target = Math.max(user.level, levelFor(user.xp, deps.config.business.levelXp));
  if (target <= user.level) return { xp: user.xp, level: user.level, levelUp: null };
  await User.updateOne({ _id: userId, level: { $lt: target } }, { $set: { level: target } }, { session });
  return { xp: user.xp, level: target, levelUp: { userId: String(userId), from: user.level, to: target } };
}

/** After the transaction: "Level 4! The Golden Badge is in the shop." */
export async function announceLevelUps(deps: Deps, levelUps: (LevelUp | null | undefined)[]): Promise<void> {
  for (const up of levelUps) {
    if (!up) continue;
    const unlocked = await ShopItem.find({ active: true, minLevel: { $gt: up.from, $lte: up.to } })
      .sort({ sortOrder: 1 })
      .select({ name: 1 })
      .lean();
    const user = await User.findById(up.userId).select({ roles: 1 }).lean();
    const parts: string[] = [];
    if (unlocked.length > 0) parts.push(`Now in the shop for you: ${unlocked.map((i) => i.name).join(', ')}.`);
    if (user?.roles.includes('tutor')) {
      const { slotSeatsByLevel, videoCallMaxPeople } = deps.config.business;
      const before = seatLimitFor(slotSeatsByLevel, up.from, videoCallMaxPeople);
      const after = seatLimitFor(slotSeatsByLevel, up.to, videoCallMaxPeople);
      if (after.faceToFace.maxSeats > before.faceToFace.maxSeats) {
        parts.push(`You can now take up to ${after.online.maxSeats} learners online and ${after.faceToFace.maxSeats} face to face per slot.`);
      }
    }
    deps.realtime.toUser(up.userId, 'level:up', { from: up.from, to: up.to });
    await notify(deps, up.userId, {
      type: 'level.up',
      title: `Level ${up.to}!`,
      body: [`You reached Level ${up.to}.`, ...parts].join(' '),
      data: { level: up.to },
    });
  }
}

export interface PointsEntryView {
  id: string;
  delta: number;
  reason: string;
  note?: string;
  balanceAfter: number;
  createdAt: string;
}

export function toPointsEntryView(e: PointsEntryDoc): PointsEntryView {
  return {
    id: String(e._id),
    delta: e.delta,
    reason: e.reason,
    note: e.note ?? undefined,
    balanceAfter: e.balanceAfter,
    createdAt: e.createdAt.toISOString(),
  };
}

/** The points history, newest first. */
export async function listPointsHistory(userId: string, query: PageQuery): Promise<Page<PointsEntryView> & { points: number }> {
  const rows = await PointsEntry.find({ user: userId })
    .sort({ createdAt: -1, _id: -1 })
    .skip((query.page - 1) * query.limit)
    .limit(query.limit + 1)
    .lean();
  const page = toPage(rows, query);
  const user = await User.findById(userId).select({ points: 1 }).lean();
  return { ...page, items: page.items.map(toPointsEntryView), points: user?.points ?? 0 };
}

/** Every user whose points differ from the sum of their ledger lines (admin check, like the Honey audit). */
export async function auditPoints(): Promise<{ userId: string; points: number; ledger: number }[]> {
  const sums = await PointsEntry.aggregate<{ _id: Types.ObjectId; total: number }>([{ $group: { _id: '$user', total: { $sum: '$delta' } } }]);
  const byUser = new Map(sums.map((s) => [String(s._id), s.total]));
  const users = await User.find({ $or: [{ points: { $gt: 0 } }, { _id: { $in: sums.map((s) => s._id) } }] })
    .select({ points: 1 })
    .lean();
  return users
    .map((u) => ({ userId: String(u._id), points: u.points, ledger: byUser.get(String(u._id)) ?? 0 }))
    .filter((r) => r.points !== r.ledger);
}
