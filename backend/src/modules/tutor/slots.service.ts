import type { ClientSession, Types } from 'mongoose';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { withTransaction } from '../../db/connect.js';
import { badRequest, conflict, forbidden, notFound } from '../../lib/errors.js';
import { pageSchema, toPage, type Page } from '../../http/validate.js';
import { Slot, type SlotStatus } from '../../models/slot.js';
import { TutoringSession } from '../../models/tutoring-session.js';
import { User } from '../../models/user.js';
import { toSlotView, type SlotView } from '../catalog/presenter.js';
import { RULES, seatLimitError, seatLimitFor, type SeatLimit } from './rules.js';

const MINUTE = 60_000;
const OPEN: SlotStatus[] = ['scheduled', 'live'];
const CLOSED: SlotStatus[] = ['completed', 'cancelled'];

/** An ISO date-time with a time zone ("2026-12-08T10:00:00+08:00"), rounded down to the minute. */
const dateTime = z.iso
  .datetime({ offset: true, message: 'Use a full date and time with a time zone.' })
  .transform((v) => new Date(Math.floor(new Date(v).getTime() / MINUTE) * MINUTE));

const slotFields = {
  startsAt: dateTime,
  endsAt: dateTime,
  topic: z.string().trim().max(200).optional(),
  capacity: z.number().int().min(1).max(RULES.slot.maxCapacity),
};

export const createSlotsSchema = z.object({
  slots: z.array(z.object(slotFields)).min(1).max(RULES.slot.maxPerRequest),
});

export const updateSlotSchema = z
  .object({ ...slotFields, topic: z.string().trim().max(200).nullable() })
  .partial()
  .strict();

export const cancelSlotSchema = z.object({ reason: z.string().trim().max(300).optional() });

interface TimeRange {
  startsAt: Date;
  endsAt: Date;
}

/** Start in the future (within 90 days), 15 minutes to 4 hours long. */
function checkTimes(now: Date, range: TimeRange, index?: number): void {
  const details = index === undefined ? undefined : { index };
  const minutes = (range.endsAt.getTime() - range.startsAt.getTime()) / MINUTE;
  if (minutes <= 0) throw badRequest('invalid_slot_time', 'The end time must be after the start time.', details);
  if (minutes < RULES.slot.minMinutes || minutes > RULES.slot.maxMinutes) {
    throw badRequest(
      'invalid_slot_time',
      `A slot must be ${RULES.slot.minMinutes} minutes to ${RULES.slot.maxMinutes / 60} hours long.`,
      details,
    );
  }
  if (range.startsAt.getTime() <= now.getTime()) {
    throw badRequest('invalid_slot_time', 'Pick a start time in the future.', details);
  }
  if (range.startsAt.getTime() > now.getTime() + RULES.slot.maxDaysAhead * 24 * 60 * MINUTE) {
    throw badRequest('invalid_slot_time', `Slots can be opened up to ${RULES.slot.maxDaysAhead} days ahead.`, details);
  }
}

/**
 * Takes the tutor's schedule lock for this transaction. Every slot change writes the same field
 * of the tutor's document first, so two transactions changing one tutor's schedule conflict and
 * one is retried after the other commits: the overlap check below can't be raced.
 * Returns the tutor's level, which sets how many seats a slot may have.
 */
async function lockSchedule(tutorId: string, session: ClientSession): Promise<{ level: number }> {
  const tutor = await User.findOneAndUpdate(
    { _id: tutorId, status: 'active', roles: 'tutor' },
    { $inc: { 'tutorProfile.scheduleVersion': 1 } },
    { session, projection: { level: 1 } },
  ).lean();
  if (!tutor) throw forbidden('Only active tutors can change slots.');
  return { level: tutor.level };
}

/** The tutor's current seat limit per slot (also shown in the app's seat picker). */
export async function getSeatLimit(deps: Deps, tutorId: string, session?: ClientSession): Promise<SeatLimit> {
  const tutor = await User.findById(tutorId).select({ level: 1 }).session(session ?? null).lean();
  if (!tutor) throw notFound('Tutor not found.');
  return seatLimitFor(deps.config.business.slotSeatsByLevel, tutor.level);
}

/** The tutor's open slot (scheduled or live) that overlaps the range; touching ends don't overlap. */
async function findOverlap(tutorId: string, range: TimeRange, session: ClientSession, exceptId?: Types.ObjectId) {
  return Slot.findOne({
    tutor: tutorId,
    status: { $in: OPEN },
    startsAt: { $lt: range.endsAt },
    endsAt: { $gt: range.startsAt },
    ...(exceptId ? { _id: { $ne: exceptId } } : {}),
  })
    .session(session)
    .lean();
}

function overlapError(other: { _id: Types.ObjectId; session: Types.ObjectId; startsAt: Date; endsAt: Date }, index?: number) {
  return conflict('slot_overlap', 'You already have a slot at that time.', {
    ...(index === undefined ? {} : { index }),
    conflictingSlot: {
      id: String(other._id),
      sessionId: String(other.session),
      startsAt: other.startsAt.toISOString(),
      endsAt: other.endsAt.toISOString(),
    },
  });
}

/** Opens slots for one of the tutor's sessions, all or none. */
export async function createSlots(
  deps: Deps,
  tutorId: string,
  sessionId: Types.ObjectId,
  input: z.infer<typeof createSlotsSchema>,
): Promise<SlotView[]> {
  const now = deps.now();
  input.slots.forEach((slot, index) => checkTimes(now, slot, index));

  // The new slots mustn't overlap each other either.
  const sorted = input.slots.map((s, index) => ({ ...s, index })).sort((a, b) => a.startsAt.getTime() - b.startsAt.getTime());
  for (let i = 1; i < sorted.length; i++) {
    if (sorted[i]!.startsAt < sorted[i - 1]!.endsAt) {
      throw badRequest('slots_overlap_each_other', 'Two of the new slots overlap.', {
        indexes: [sorted[i - 1]!.index, sorted[i]!.index],
      });
    }
  }

  const created = await withTransaction(async (session) => {
    const owned = await TutoringSession.findOne({ _id: sessionId, tutor: tutorId }).session(session).lean();
    if (!owned) throw notFound('Session not found.');
    if (!owned.active) throw conflict('session_inactive', 'Turn this session back on before adding slots.');

    const { level } = await lockSchedule(tutorId, session);
    const limit = seatLimitFor(deps.config.business.slotSeatsByLevel, level);
    input.slots.forEach((slot, index) => {
      if (slot.capacity > limit.maxSeatsPerSlot) throw seatLimitError(limit, index);
    });
    for (const slot of sorted) {
      const other = await findOverlap(tutorId, slot, session);
      if (other) throw overlapError(other, slot.index);
    }
    return Slot.insertMany(
      input.slots.map((s) => ({ ...s, session: sessionId, tutor: tutorId, status: 'scheduled', bookedCount: 0 })),
      { session },
    );
  });
  return created.map((s) => toSlotView(s.toObject())).sort((a, b) => a.startsAt.localeCompare(b.startsAt));
}

/**
 * Changes a slot that hasn't started. Times move only while nobody has booked (learners booked
 * that time); capacity never drops below the seats already taken. The update filter repeats both
 * checks, so a booking that lands in between can't be lost.
 */
export async function updateSlot(
  deps: Deps,
  tutorId: string,
  slotId: Types.ObjectId,
  input: z.infer<typeof updateSlotSchema>,
): Promise<SlotView> {
  const now = deps.now();
  const updated = await withTransaction(async (session) => {
    const slot = await Slot.findOne({ _id: slotId, tutor: tutorId }).session(session).lean();
    if (!slot) throw notFound('Slot not found.');
    if (slot.status !== 'scheduled' || slot.startsAt <= now) {
      throw conflict('slot_not_editable', 'Only slots that haven’t started can be changed.');
    }

    const range = { startsAt: input.startsAt ?? slot.startsAt, endsAt: input.endsAt ?? slot.endsAt };
    const moving = range.startsAt.getTime() !== slot.startsAt.getTime() || range.endsAt.getTime() !== slot.endsAt.getTime();
    if (moving) {
      if (slot.bookedCount > 0) {
        throw conflict('slot_has_bookings', 'Learners have already booked this time, so it can’t be moved.');
      }
      checkTimes(now, range);
      await lockSchedule(tutorId, session);
      const other = await findOverlap(tutorId, range, session, slot._id);
      if (other) throw overlapError(other);
    }
    const capacity = input.capacity ?? slot.capacity;
    if (capacity > slot.capacity) {
      // More seats than the slot has now: only up to the tutor's level limit. (Keeping or lowering
      // an existing number is always fine, even if the limits were changed since.)
      const limit = await getSeatLimit(deps, tutorId, session);
      if (capacity > limit.maxSeatsPerSlot) throw seatLimitError(limit);
    }
    if (capacity < slot.bookedCount) {
      throw conflict('capacity_below_booked', `${slot.bookedCount} seats are already booked; capacity can’t go below that.`, {
        bookedCount: slot.bookedCount,
      });
    }

    const set: Record<string, unknown> = { ...range, capacity };
    const unset: Record<string, 1> = {};
    if (input.topic === null || input.topic === '') unset['topic'] = 1;
    else if (input.topic !== undefined) set['topic'] = input.topic;

    const result = await Slot.findOneAndUpdate(
      { _id: slot._id, status: 'scheduled', bookedCount: moving ? 0 : { $lte: capacity } },
      { $set: set, ...(Object.keys(unset).length ? { $unset: unset } : {}) },
      { session, returnDocument: 'after' },
    ).lean();
    if (!result) throw conflict('slot_changed', 'Someone just booked this slot. Please check it and try again.');
    return result;
  });
  return toSlotView(updated);
}

/**
 * Cancels a slot nobody has booked. (Phase 4 extends this: cancelling a booked slot refunds every
 * learner's Honey and voucher.)
 */
export async function cancelSlot(
  deps: Deps,
  tutorId: string,
  slotId: Types.ObjectId,
  input: z.infer<typeof cancelSlotSchema>,
): Promise<SlotView> {
  const slot = await Slot.findOneAndUpdate(
    { _id: slotId, tutor: tutorId, status: 'scheduled', bookedCount: 0 },
    { $set: { status: 'cancelled', cancelledAt: deps.now(), ...(input.reason ? { cancelReason: input.reason } : {}) } },
    { returnDocument: 'after' },
  ).lean();
  if (slot) return toSlotView(slot);

  const existing = await Slot.findOne({ _id: slotId, tutor: tutorId }).lean();
  if (!existing) throw notFound('Slot not found.');
  if (existing.status !== 'scheduled') throw conflict('slot_not_cancellable', `This slot is already ${existing.status}.`);
  throw conflict('slot_has_bookings', 'Learners have booked this slot, so it can’t be cancelled yet.');
}

export const ownSlotsSchema = pageSchema.extend({ when: z.enum(['upcoming', 'past']).default('upcoming') });

export interface OwnSlotView extends SlotView {
  bookedCount: number;
  session: { id: string; title: string; priceHoney: number };
  cancelledAt?: string;
}

/** The tutor's schedule: upcoming (soonest first) or past and cancelled (latest first). */
export async function listOwnSlots(
  deps: Deps,
  tutorId: string,
  query: z.infer<typeof ownSlotsSchema>,
): Promise<Page<OwnSlotView>> {
  const now = deps.now();
  const filter =
    query.when === 'upcoming'
      ? { tutor: tutorId, status: { $in: OPEN }, endsAt: { $gt: now } }
      : { tutor: tutorId, $or: [{ status: { $in: CLOSED } }, { endsAt: { $lte: now } }] };
  const slots = await Slot.find(filter)
    .sort({ startsAt: query.when === 'upcoming' ? 1 : -1, _id: 1 })
    .skip((query.page - 1) * query.limit)
    .limit(query.limit + 1)
    .lean();
  const sessions = await TutoringSession.find({ _id: { $in: [...new Set(slots.map((s) => String(s.session)))] } })
    .select({ title: 1, priceHoney: 1 })
    .lean();
  const byId = new Map(sessions.map((s) => [String(s._id), s]));
  const items = slots.map((s): OwnSlotView => {
    const parent = byId.get(String(s.session));
    return {
      ...toSlotView(s),
      bookedCount: s.bookedCount,
      session: { id: String(s.session), title: parent?.title ?? '', priceHoney: parent?.priceHoney ?? 0 },
      cancelledAt: s.cancelledAt?.toISOString(),
    };
  });
  return toPage(items, query);
}
