import type { ClientSession, Types } from 'mongoose';
import { conflict, notFound } from '../../lib/errors.js';
import { InventoryItem, type InventoryItemDoc } from '../../models/inventory-item.js';

/**
 * Vouchers from the shop take Honey off a booking; SkillHive funds the difference, so the tutor
 * still earns the full price (BUILD_PLAN §2, "Vouchers").
 */

export interface VoucherTerms {
  percentOff?: number | null;
  honeyOff?: number | null;
}

/** Honey off `priceHoney`: whole Honey, never more than the price. */
export function discountFor(priceHoney: number, terms: VoucherTerms | null | undefined): number {
  if (!terms) return 0;
  const raw = terms.percentOff ? Math.floor((priceHoney * terms.percentOff) / 100) : (terms.honeyOff ?? 0);
  return Math.max(0, Math.min(priceHoney, raw));
}

export interface VoucherView {
  id: string;
  name: string;
  code?: string;
  percentOff?: number;
  honeyOff?: number;
}

export function toVoucherView(item: Pick<InventoryItemDoc, '_id' | 'name' | 'voucher'>): VoucherView {
  return {
    id: String(item._id),
    name: item.name,
    code: item.voucher?.code ?? undefined,
    percentOff: item.voucher?.percentOff ?? undefined,
    honeyOff: item.voucher?.honeyOff ?? undefined,
  };
}

/** The learner's vouchers that can still be used. */
export function ownedVouchers(userId: string) {
  return InventoryItem.find({ owner: userId, kind: 'voucher', status: 'owned' }).sort({ createdAt: 1 }).lean();
}

/** Reads one of the learner's unused vouchers without using it. */
export async function findOwnedVoucher(userId: string, itemId: Types.ObjectId, session?: ClientSession) {
  const item = await InventoryItem.findOne({ _id: itemId, owner: userId, kind: 'voucher' })
    .session(session ?? null)
    .lean();
  if (!item) throw notFound('Voucher not found.');
  if (item.status !== 'owned') throw conflict('voucher_used', 'This voucher has already been used.');
  return item;
}

/** owned → used in one step, so one voucher can't pay for two bookings. */
export async function useVoucher(session: ClientSession, userId: string, itemId: Types.ObjectId, bookingId: Types.ObjectId, now: Date) {
  const used = await InventoryItem.findOneAndUpdate(
    { _id: itemId, owner: userId, kind: 'voucher', status: 'owned' },
    { $set: { status: 'used', usedOn: { kind: 'booking', id: bookingId }, usedAt: now } },
    { session, returnDocument: 'after' },
  ).lean();
  if (used) return used;
  // Explains why (not yours, or already used); never hands back a voucher it didn't mark used.
  await findOwnedVoucher(userId, itemId, session);
  throw conflict('voucher_used', 'This voucher has already been used.');
}

/** A refunded booking gives its voucher back (Q5). */
export async function returnVoucher(session: ClientSession, itemId: Types.ObjectId, bookingId: Types.ObjectId): Promise<void> {
  await InventoryItem.updateOne(
    { _id: itemId, status: 'used', 'usedOn.id': bookingId },
    { $set: { status: 'owned' }, $unset: { usedOn: 1, usedAt: 1 } },
    { session },
  );
}
