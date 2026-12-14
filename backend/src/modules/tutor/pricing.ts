import type { ClientSession, Types } from 'mongoose';
import { Slot } from '../../models/slot.js';
import { TutoringSession } from '../../models/tutoring-session.js';

/**
 * Prices live on topics (slots): a tutor prices each topic of a session on its own. The session
 * keeps the lowest open one as its "from" price for cards and the price sorts.
 */

/** What one seat in a topic costs: its own price, or the session's for slots opened before topics had prices. */
export function topicPrice(
  slot: { priceHoney?: number | null },
  session: { priceHoney?: number | null } | null | undefined,
): number {
  return slot.priceHoney ?? session?.priceHoney ?? 0;
}

/**
 * Sets the session's price to the lowest price among its open topics (scheduled or live, not
 * over). Run inside the transaction that opens, changes or closes a topic. Slots opened before
 * topics had prices first get the session's current price written on them, so moving the
 * session's price can't change theirs. With no open topic left, the last price stays.
 */
export async function refreshSessionPrice(sessionId: Types.ObjectId, now: Date, session: ClientSession): Promise<void> {
  const ts = await TutoringSession.findById(sessionId).select({ priceHoney: 1 }).session(session).lean();
  if (!ts) return;
  if (ts.priceHoney) {
    await Slot.updateMany({ session: sessionId, priceHoney: null }, { $set: { priceHoney: ts.priceHoney } }, { session });
  }
  const cheapest = await Slot.findOne({
    session: sessionId,
    status: { $in: ['scheduled', 'live'] },
    endsAt: { $gt: now },
    priceHoney: { $ne: null },
  })
    .sort({ priceHoney: 1 })
    .select({ priceHoney: 1 })
    .session(session)
    .lean();
  if (cheapest?.priceHoney && cheapest.priceHoney !== ts.priceHoney) {
    await TutoringSession.updateOne({ _id: sessionId }, { $set: { priceHoney: cheapest.priceHoney } }, { session });
  }
}
