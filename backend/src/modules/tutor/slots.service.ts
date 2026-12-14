import type { ClientSession, Types } from 'mongoose';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { withTransaction } from '../../db/connect.js';
import { badRequest, conflict, forbidden, notFound } from '../../lib/errors.js';
import { pageSchema, toPage, type Page } from '../../http/validate.js';
import { Booking } from '../../models/booking.js';
import { Slot, SLOT_MODES, type SlotDoc, type SlotStatus } from '../../models/slot.js';
import { TutoringSession } from '../../models/tutoring-session.js';
import { User } from '../../models/user.js';
import { formatWhen } from '../bookings/bookings.service.js';
import { toSlotView, type SlotView } from '../catalog/presenter.js';
import { notify } from '../notifications/notifications.service.js';
import { announcePost } from '../social/feed.service.js';
import { refreshSessionPrice, topicPrice } from './pricing.js';
import { assertSeatsAllowed, RULES, seatLimitFor, type SeatLimit } from './rules.js';

const MINUTE = 60_000;
const OPEN: SlotStatus[] = ['scheduled', 'live'];
const CLOSED: SlotStatus[] = ['completed', 'cancelled'];

/** An ISO date-time with a time zone ("2026-12-08T10:00:00+08:00"), rounded down to the minute. */
const dateTime = z.iso
  .datetime({ offset: true, message: 'Use a full date and time with a time zone.' })
  .transform((v) => new Date(Math.floor(new Date(v).getTime() / MINUTE) * MINUTE));

const priceField = z.number('Enter the price in Honey.').int('Honey prices are whole numbers.').min(1).max(RULES.maxPriceHoney);

const slotFields = {
  startsAt: dateTime,
  endsAt: dateTime,
  topic: z.string().trim().max(200).optional(),
  description: z.string().trim().max(500).optional(),
  /** Each topic's own price. Older apps leave it out and the session's price applies. */
  priceHoney: priceField.optional(),
  capacity: z.number().int().min(1).max(RULES.slot.maxCapacity),
};

const PRICE_REQUIRED = 'Set a price for this topic.';

const modeField = z.enum(SLOT_MODES);
const venueField = z.string().trim().min(2, 'Add where the class meets, e.g. "Room 301, CCS Building".').max(120);
const VENUE_REQUIRED = 'A face-to-face class needs a venue, e.g. "Room 301, CCS Building".';

/** A new slot: online unless it says otherwise. A venue sent with an online slot is dropped. */
const newSlotSchema = z
  .object({ ...slotFields, mode: modeField.default('online'), venue: venueField.optional() })
  .superRefine((slot, ctx) => {
    if (slot.mode === 'face_to_face' && !slot.venue) ctx.addIssue({ code: 'custom', path: ['venue'], message: VENUE_REQUIRED });
  })
  .transform(({ venue, ...slot }) => (slot.mode === 'face_to_face' ? { ...slot, venue } : slot));

export const createSlotsSchema = z.object({
  slots: z.array(newSlotSchema).min(1).max(RULES.slot.maxPerRequest),
});

export const updateSlotSchema = z
  .object({
    ...slotFields,
    topic: z.string().trim().max(200).nullable(),
    description: z.string().trim().max(500).nullable(),
    priceHoney: priceField,
    mode: modeField,
    venue: venueField,
  })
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
  return seatLimitAt(deps, tutor.level);
}

function seatLimitAt(deps: Deps, level: number): SeatLimit {
  return seatLimitFor(deps.config.business.slotSeatsByLevel, level, deps.config.business.videoCallMaxPeople);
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
    // Each topic has its own price; one an older app sends without a price costs the session's.
    const priced = input.slots.map((s, index) => {
      const priceHoney = s.priceHoney ?? owned.priceHoney ?? undefined;
      if (!priceHoney) throw badRequest('price_required', PRICE_REQUIRED, { index });
      return { ...s, priceHoney };
    });

    const { level } = await lockSchedule(tutorId, session);
    const limit = seatLimitAt(deps, level);
    input.slots.forEach((slot, index) => assertSeatsAllowed(limit, slot.mode, slot.capacity, index));
    for (const slot of sorted) {
      const other = await findOverlap(tutorId, slot, session);
      if (other) throw overlapError(other, slot.index);
    }
    const slots = await Slot.insertMany(
      priced.map((s) => ({ ...s, session: sessionId, tutor: tutorId, status: 'scheduled', bookedCount: 0 })),
      { session },
    );
    await refreshSessionPrice(sessionId, now, session);
    // The feed (FEED_PLAN F1): the session's first times post it; later ones move it back to the top.
    await TutoringSession.updateOne(
      { _id: sessionId },
      { $set: { postedAt: now, post: { kind: owned.postedAt ? 'new_times' : 'new_session', newTimes: slots.length } } },
      { session },
    );
    return slots;
  });
  await announcePost(deps, tutorId, sessionId);
  return created.map((s) => toSlotView(s.toObject())).sort((a, b) => a.startsAt.localeCompare(b.startsAt));
}

/**
 * Changes a slot that hasn't started. Time and class type (online or face to face) change only
 * while nobody has booked, since learners booked exactly that; capacity never drops below the
 * seats already taken. The update filter repeats both checks, so a booking that lands in between
 * can't be lost. The venue may change after booking (a room swap); the booked learners are told.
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
    const mode = input.mode ?? slot.mode;
    const modeChanged = mode !== slot.mode;
    if (modeChanged && slot.bookedCount > 0) {
      const booked = slot.mode === 'online' ? 'an online class' : 'a face-to-face class';
      throw conflict('slot_has_bookings', `Learners have already booked this as ${booked}, so that can’t change.`);
    }
    const venue = mode === 'face_to_face' ? (input.venue ?? slot.venue ?? undefined) : undefined;
    if (mode === 'face_to_face' && !venue) throw badRequest('venue_required', VENUE_REQUIRED);

    const capacity = input.capacity ?? slot.capacity;
    if (capacity > slot.capacity || modeChanged) {
      // More seats, or a new class type: only up to the tutor's limit for it. (Keeping or lowering
      // an existing number is always fine, even if the limits were changed since.)
      assertSeatsAllowed(await getSeatLimit(deps, tutorId, session), mode, capacity);
    }
    if (capacity < slot.bookedCount) {
      throw conflict('capacity_below_booked', `${slot.bookedCount} seats are already booked; capacity can’t go below that.`, {
        bookedCount: slot.bookedCount,
      });
    }

    const set: Record<string, unknown> = { ...range, capacity, mode };
    const unset: Record<string, 1> = {};
    if (input.topic === null || input.topic === '') unset['topic'] = 1;
    else if (input.topic !== undefined) set['topic'] = input.topic;
    if (input.description === null || input.description === '') unset['description'] = 1;
    else if (input.description !== undefined) set['description'] = input.description;
    // A new price is for seats booked from now on; bookings keep the price they were made at.
    if (input.priceHoney !== undefined) set['priceHoney'] = input.priceHoney;
    if (venue) set['venue'] = venue;
    else unset['venue'] = 1;

    const result = await Slot.findOneAndUpdate(
      { _id: slot._id, status: 'scheduled', bookedCount: moving || modeChanged ? 0 : { $lte: capacity } },
      { $set: set, ...(Object.keys(unset).length ? { $unset: unset } : {}) },
      { session, returnDocument: 'after' },
    ).lean();
    if (!result) throw conflict('slot_changed', 'Someone just booked this slot. Please check it and try again.');
    if (input.priceHoney !== undefined) await refreshSessionPrice(slot.session, now, session);
    return { before: slot, after: result };
  });
  await announceVenueChange(deps, updated.before, updated.after);
  return toSlotView(updated.after);
}

/** A room swap after learners booked: each of them is told where the class meets now. */
async function announceVenueChange(deps: Deps, before: SlotDoc, after: SlotDoc): Promise<void> {
  if (after.mode !== 'face_to_face' || !after.venue || after.venue === before.venue) return;
  const booked = await Booking.find({ slot: after._id, status: 'confirmed' }).select({ learner: 1 }).lean();
  if (booked.length === 0) return;
  const ts = await TutoringSession.findById(after.session).select({ title: 1 }).lean();
  const payload = { slotId: String(after._id), venue: after.venue };
  for (const { learner } of booked) deps.realtime.toUser(String(learner), 'slot:updated', payload);
  await notify(
    deps,
    booked.map((b) => b.learner),
    {
      type: 'slot.venue_changed',
      title: 'New room for your class',
      body: `${ts?.title ?? 'Your session'} (${formatWhen(after.startsAt, deps.config.timezone)}) now meets at ${after.venue}.`,
      data: { slotId: String(after._id) },
    },
  );
}

export const ownSlotsSchema = pageSchema.extend({ when: z.enum(['upcoming', 'past']).default('upcoming') });

export interface OwnSlotView extends SlotView {
  bookedCount: number;
  /** `priceHoney` here is this topic's price, as on the slot. */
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
      ...toSlotView(s, parent?.priceHoney),
      bookedCount: s.bookedCount,
      session: { id: String(s.session), title: parent?.title ?? '', priceHoney: topicPrice(s, parent) },
      cancelledAt: s.cancelledAt?.toISOString(),
    };
  });
  return toPage(items, query);
}
