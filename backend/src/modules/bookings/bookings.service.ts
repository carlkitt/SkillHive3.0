import { Types, type ClientSession } from 'mongoose';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { withTransaction } from '../../db/connect.js';
import { duplicateKeyField } from '../../db/errors.js';
import { conflict, notFound } from '../../lib/errors.js';
import { objectIdSchema, pageSchema, toPage, type Page } from '../../http/validate.js';
import { Booking, type BookingDoc, type BookingStatus, type CancelledBy } from '../../models/booking.js';
import { Category } from '../../models/category.js';
import { Slot, type SlotDoc } from '../../models/slot.js';
import { TutoringSession, type TutoringSessionDoc } from '../../models/tutoring-session.js';
import { User } from '../../models/user.js';
import { recordAudit, type AuditEntry } from '../audit/audit.service.js';
import {
  TUTOR_PUBLIC_FIELDS,
  toCategoryView,
  toSessionImageView,
  toSlotView,
  type CategoryView,
  type SessionImageView,
  type SlotView,
} from '../catalog/presenter.js';
import { track } from '../gamification/missions.service.js';
import { closeVideoRoom } from '../live/video.js';
import { addXp, announceLevelUps, type LevelUp } from '../gamification/points.service.js';
import { notify } from '../notifications/notifications.service.js';
import { reviewsForBookings } from '../reviews/reviews.service.js';
import { toPublicUser, type PublicUser } from '../users/presenter.js';
import { credit, debit, getWallet, type WalletState } from '../wallet/wallet.service.js';
import { refreshSessionPrice, topicPrice } from '../tutor/pricing.js';
import { discountFor, findOwnedVoucher, ownedVouchers, returnVoucher, toVoucherView, useVoucher, type VoucherView } from './vouchers.js';

/**
 * Bookings (BUILD_PLAN §7 rules 5 and 6). Booking takes the seat, uses the voucher, takes the
 * Honey and records the booking in one transaction: any failure undoes all of it. The Honey is
 * held until the session ends, then goes to the tutor in full, or back to the learner on a
 * refund (with the voucher and the seat).
 */

const HOUR = 3_600_000;

export const bookSchema = z.object({
  slotId: objectIdSchema,
  voucherItemId: objectIdSchema.nullish(),
  /** What the learner was shown; if the amount changed since, nothing is booked. */
  expectedPaidHoney: z.number().int().min(0).optional(),
});
export const quoteSchema = z.object({ slotId: objectIdSchema, voucherItemId: objectIdSchema.optional() });
export const bookingListSchema = pageSchema.extend({ when: z.enum(['upcoming', 'past']).default('upcoming') });
export const declineSchema = z.object({ reason: z.string().trim().min(3, 'Tell the learner why, in a few words.').max(300) });

export interface Problem {
  code: string;
  message: string;
}

type SlotRow = Pick<SlotDoc, '_id' | 'session' | 'tutor' | 'status' | 'startsAt' | 'bookedCount' | 'capacity'>;

/** Why this learner can't book this slot right now, or null. Used by the quote and the cart. */
export function slotProblem(
  slot: SlotRow | undefined,
  open: boolean,
  learnerId: string,
  alreadyBooked: boolean,
  now: Date,
): Problem | null {
  if (!slot || slot.status !== 'scheduled' || !open) return { code: 'slot_unavailable', message: 'This time is no longer open for booking.' };
  if (slot.startsAt <= now) return { code: 'slot_started', message: 'This session has already started.' };
  if (String(slot.tutor) === learnerId) return { code: 'own_slot', message: 'You can’t book your own session.' };
  if (alreadyBooked) return { code: 'already_booked', message: 'You already have a seat in this slot.' };
  if (slot.bookedCount >= slot.capacity) return { code: 'slot_full', message: 'This slot is full. Pick another time.' };
  return null;
}

/** Everything needed to judge several slots for one learner, loaded in a few queries. */
export async function bookingContext(slotIds: Types.ObjectId[], learnerId: string) {
  const slots = await Slot.find({ _id: { $in: slotIds } }).lean();
  const sessions = await TutoringSession.find({ _id: { $in: slots.map((s) => s.session) } }).lean();
  const openCategories = await Category.find({ _id: { $in: sessions.map((s) => s.category) }, active: true }).select({ _id: 1 }).lean();
  const tutors = await User.find({ _id: { $in: slots.map((s) => s.tutor) }, status: 'active', roles: 'tutor' })
    .select(TUTOR_PUBLIC_FIELDS)
    .lean();
  const booked = await Booking.find({ learner: learnerId, slot: { $in: slotIds }, status: 'confirmed' }).select({ slot: 1 }).lean();

  const slotById = new Map(slots.map((s) => [String(s._id), s]));
  const sessionById = new Map(sessions.map((s) => [String(s._id), s]));
  const categoryOpen = new Set(openCategories.map((c) => String(c._id)));
  const tutorById = new Map(tutors.map((t) => [String(t._id), t]));
  const bookedSlots = new Set(booked.map((b) => String(b.slot)));

  return {
    slot: (id: Types.ObjectId | string) => slotById.get(String(id)),
    session: (slot: SlotRow) => sessionById.get(String(slot.session)),
    tutor: (slot: SlotRow) => tutorById.get(String(slot.tutor)),
    /** The session is on, its category is on, and its tutor is an active tutor (as in the catalog). */
    open(slot: SlotRow): boolean {
      const ts = sessionById.get(String(slot.session));
      return Boolean(ts?.active && categoryOpen.has(String(ts.category)) && tutorById.has(String(slot.tutor)));
    },
    booked: (slotId: Types.ObjectId | string) => bookedSlots.has(String(slotId)),
  };
}

// ---------------------------------------------------------------------------------------------
// Views

export interface BookingView {
  id: string;
  status: BookingStatus;
  escrow: string;
  priceHoney: number;
  discountHoney: number;
  paidHoney: number;
  voucher?: { name: string; code?: string };
  startsAt: string;
  endsAt: string;
  slot: SlotView | null;
  session: BookedSessionView;
  tutor: PublicUser | null;
  /** Learners may cancel up to CANCEL_WINDOW_HOURS before the start (full refund). */
  cancel: { allowed: boolean; deadline: string };
  cancelledBy?: string;
  cancelReason?: string;
  cancelledAt?: string;
  declinedAt?: string;
  completedAt?: string;
  /** The learner's review, once written; canReview while a completed booking has none. */
  review: { id: string; rating: number; comment: string } | null;
  canReview: boolean;
  createdAt: string;
}

/** The booked session as the learner's Bookings page shows it: what it is about and its cover. */
export interface BookedSessionView {
  id: string;
  title: string;
  description: string;
  skills: string[];
  /** Null once the session or its category is gone. */
  category: Pick<CategoryView, 'id' | 'name' | 'color' | 'icon'> | null;
  /** The session's first picture; null without pictures. */
  picture: SessionImageView | null;
}

function cancelDeadline(deps: Deps, startsAt: Date): Date {
  return new Date(startsAt.getTime() - deps.config.business.bookings.cancelWindowHours * HOUR);
}

export async function toBookingViews(deps: Deps, bookings: BookingDoc[]): Promise<BookingView[]> {
  if (bookings.length === 0) return [];
  const slots = new Map((await Slot.find({ _id: { $in: bookings.map((b) => b.slot) } }).lean()).map((s) => [String(s._id), s]));
  const sessionRows = await TutoringSession.find({ _id: { $in: bookings.map((b) => b.session) } })
    .select({ title: 1, description: 1, skills: 1, category: 1, images: 1 })
    .lean();
  const sessions = new Map(sessionRows.map((s) => [String(s._id), s]));
  const categories = new Map(
    (await Category.find({ _id: { $in: sessionRows.map((s) => s.category) } }).lean()).map((c) => [String(c._id), toCategoryView(c)]),
  );
  const tutors = new Map(
    (await User.find({ _id: { $in: bookings.map((b) => b.tutor) } }).select(TUTOR_PUBLIC_FIELDS).lean()).map((u) => [String(u._id), u]),
  );
  const reviews = await reviewsForBookings(bookings.filter((b) => b.status === 'completed').map((b) => b._id));
  const now = deps.now();
  return bookings.map((b) => {
    const slot = slots.get(String(b.slot));
    const tutor = tutors.get(String(b.tutor));
    const deadline = cancelDeadline(deps, b.startsAt);
    const review = reviews.get(String(b._id)) ?? null;
    return {
      id: String(b._id),
      status: b.status,
      escrow: b.escrow,
      priceHoney: b.priceHoney,
      discountHoney: b.discountHoney,
      paidHoney: b.paidHoney,
      voucher: b.voucher?.name ? { name: b.voucher.name, code: b.voucher.code ?? undefined } : undefined,
      startsAt: b.startsAt.toISOString(),
      endsAt: b.endsAt.toISOString(),
      slot: slot ? toSlotView(slot) : null,
      session: bookedSession(String(b.session), sessions.get(String(b.session)), categories),
      tutor: tutor ? toPublicUser(tutor) : null,
      cancel: { allowed: b.status === 'confirmed' && now <= deadline, deadline: deadline.toISOString() },
      cancelledBy: b.cancelledBy ?? undefined,
      cancelReason: b.cancelReason ?? undefined,
      cancelledAt: b.cancelledAt?.toISOString(),
      declinedAt: b.declinedAt?.toISOString(),
      completedAt: b.completedAt?.toISOString(),
      review,
      canReview: b.status === 'completed' && !review,
      createdAt: b.createdAt.toISOString(),
    };
  });
}

type BookedSessionRow = Pick<TutoringSessionDoc, 'title' | 'description' | 'skills' | 'category' | 'images'>;

function bookedSession(id: string, row: BookedSessionRow | undefined, categories: Map<string, CategoryView>): BookedSessionView {
  const category = row ? categories.get(String(row.category)) : undefined;
  const first = row?.images?.[0];
  return {
    id,
    title: row?.title ?? 'Session',
    description: row?.description ?? '',
    skills: row?.skills ?? [],
    category: category ? { id: category.id, name: category.name, color: category.color, icon: category.icon } : null,
    picture: first ? toSessionImageView(first) : null,
  };
}

// ---------------------------------------------------------------------------------------------
// Quote and booking

/** What the checkout sheet shows: price, voucher, total and the balance before and after. */
export async function quoteBooking(deps: Deps, learnerId: string, input: z.infer<typeof quoteSchema>) {
  const now = deps.now();
  const ctx = await bookingContext([input.slotId], learnerId);
  const slot = ctx.slot(input.slotId);
  if (!slot) throw notFound('Slot not found.');
  const ts = ctx.session(slot);
  if (!ts) throw notFound('Slot not found.');

  const vouchers = await ownedVouchers(learnerId);
  const chosen = input.voucherItemId ? await findOwnedVoucher(learnerId, input.voucherItemId) : null;
  // The topic's own price.
  const priceHoney = topicPrice(slot, ts);
  const discountHoney = discountFor(priceHoney, chosen?.voucher);
  const paidHoney = priceHoney - discountHoney;
  const { balance } = await getWallet(learnerId);
  const problem = slotProblem(slot, ctx.open(slot), learnerId, ctx.booked(slot._id), now);

  return {
    slot: toSlotView(slot, ts.priceHoney),
    session: { id: String(ts._id), title: ts.title },
    priceHoney,
    voucher: chosen ? toVoucherView(chosen) : null,
    discountHoney,
    paidHoney,
    balance,
    balanceAfter: balance - paidHoney,
    /** Honey to top up first; 0 when the balance covers it. */
    shortBy: Math.max(0, paidHoney - balance),
    canBook: problem === null && paidHoney <= balance,
    problem,
    vouchers: vouchers.map((v) => ({ ...toVoucherView(v), discountHoney: discountFor(priceHoney, v.voucher) })),
    cancelDeadline: cancelDeadline(deps, slot.startsAt).toISOString(),
  };
}

/** Explains why the seat couldn't be taken. */
async function explainUnbookable(session: ClientSession, slotId: Types.ObjectId, now: Date): Promise<never> {
  const slot = await Slot.findById(slotId).session(session).lean();
  if (!slot) throw notFound('Slot not found.');
  const problem = slotProblem(slot, true, '', false, now) ?? { code: 'slot_unavailable', message: 'This time is no longer open for booking.' };
  throw conflict(problem.code, problem.message);
}

interface BookRequest {
  slotId: Types.ObjectId;
  voucherItemId?: Types.ObjectId | null;
  expectedPaidHoney?: number;
}

/**
 * Books one seat inside the caller's transaction (rule 5): seat (only if one is left and the
 * slot is still open and in the future) → checks → voucher → booking → Honey. Throws on any
 * problem; the caller's transaction then undoes everything.
 */
export async function bookInSession(
  deps: Deps,
  session: ClientSession,
  learnerId: string,
  req: BookRequest,
  now: Date,
): Promise<{ booking: BookingDoc; wallet?: WalletState }> {
  const slot = await Slot.findOneAndUpdate(
    { _id: req.slotId, status: 'scheduled', startsAt: { $gt: now }, $expr: { $lt: ['$bookedCount', '$capacity'] } },
    { $inc: { bookedCount: 1 } },
    { session, returnDocument: 'after' },
  ).lean();
  if (!slot) return explainUnbookable(session, req.slotId, now);
  if (String(slot.tutor) === learnerId) throw conflict('own_slot', 'You can’t book your own session.');

  const ts = await TutoringSession.findOne({ _id: slot.session, active: true }).session(session).lean();
  const open =
    ts &&
    (await Category.exists({ _id: ts.category, active: true }).session(session)) &&
    (await User.exists({ _id: slot.tutor, status: 'active', roles: 'tutor' }).session(session));
  if (!ts || !open) throw conflict('slot_unavailable', 'This time is no longer open for booking.');
  if (await Booking.exists({ slot: slot._id, learner: learnerId, status: 'confirmed' }).session(session)) {
    throw conflict('already_booked', 'You already have a seat in this slot.');
  }

  const bookingId = new Types.ObjectId();
  const voucher = req.voucherItemId ? await useVoucher(session, learnerId, req.voucherItemId, bookingId, now) : null;
  // The topic's own price, as the slot holds it now.
  const priceHoney = topicPrice(slot, ts);
  const discountHoney = discountFor(priceHoney, voucher?.voucher);
  const paidHoney = priceHoney - discountHoney;
  if (req.expectedPaidHoney !== undefined && req.expectedPaidHoney !== paidHoney) {
    throw conflict('price_changed', `The total is now ${paidHoney} Honey. Please check it and try again.`, {
      priceHoney,
      discountHoney,
      paidHoney,
    });
  }

  let booking: BookingDoc;
  try {
    const [created] = await Booking.create(
      [
        {
          _id: bookingId,
          learner: learnerId,
          slot: slot._id,
          session: ts._id,
          tutor: slot.tutor,
          startsAt: slot.startsAt,
          endsAt: slot.endsAt,
          status: 'confirmed',
          escrow: 'held',
          priceHoney,
          discountHoney,
          paidHoney,
          voucher: voucher ? { item: voucher._id, name: voucher.name, code: voucher.voucher?.code } : undefined,
        },
      ],
      { session },
    );
    booking = created!.toObject();
  } catch (err) {
    if (duplicateKeyField(err) === 'slot') throw conflict('already_booked', 'You already have a seat in this slot.');
    throw err;
  }

  const wallet =
    paidHoney > 0
      ? await debit(
          session,
          {
            userId: learnerId,
            type: 'booking_payment',
            key: `booking:${String(bookingId)}:paid`,
            ref: { kind: 'booking', id: bookingId },
            note: `${ts.title}, ${formatWhen(slot.startsAt, deps.config.timezone)}`,
          },
          paidHoney,
        )
      : undefined;
  return { booking, wallet };
}

/** The checkout sheet's one-tap booking. */
export async function bookSlot(deps: Deps, learnerId: string, input: z.infer<typeof bookSchema>) {
  const now = deps.now();
  const { booking, wallet } = await withTransaction((session) => bookInSession(deps, session, learnerId, input, now));
  await announceBooked(deps, [booking], wallet);
  const [view] = await toBookingViews(deps, [booking]);
  return { booking: view!, wallet: wallet ?? (await getWallet(learnerId)) };
}

/** After a booking commits: wallet and tutor updates, the tutor's notification, mission counts. */
export async function announceBooked(deps: Deps, bookings: BookingDoc[], wallet: WalletState | undefined): Promise<void> {
  const learnerId = bookings[0] ? String(bookings[0].learner) : null;
  if (!learnerId) return;
  if (wallet) deps.realtime.toUser(learnerId, 'wallet:updated', { wallet });
  const learner = await User.findById(learnerId).select({ fullName: 1 }).lean();
  const titles = await sessionTitles(bookings);
  for (const b of bookings) {
    deps.realtime.toUser(String(b.tutor), 'booking:new', { bookingId: String(b._id), slotId: String(b.slot) });
    await notify(deps, b.tutor, {
      type: 'booking.new',
      title: 'New booking',
      body: `${learner?.fullName ?? 'A learner'} booked ${titles.get(String(b.session)) ?? 'your session'}, ${formatWhen(b.startsAt, deps.config.timezone)}.`,
      data: { bookingId: String(b._id), slotId: String(b.slot) },
    });
  }
  await track(deps, learnerId, 'booking_made', bookings.length);
}

async function sessionTitles(bookings: Pick<BookingDoc, 'session'>[]): Promise<Map<string, string>> {
  const rows = await TutoringSession.find({ _id: { $in: bookings.map((b) => b.session) } }).select({ title: 1 }).lean();
  return new Map(rows.map((s) => [String(s._id), s.title]));
}

// ---------------------------------------------------------------------------------------------
// Learner's bookings

export async function listMyBookings(deps: Deps, learnerId: string, query: z.infer<typeof bookingListSchema>): Promise<Page<BookingView>> {
  const now = deps.now();
  const filter =
    query.when === 'upcoming'
      ? { learner: learnerId, status: 'confirmed' as const, endsAt: { $gt: now } }
      : { learner: learnerId, $or: [{ status: { $ne: 'confirmed' as const } }, { endsAt: { $lte: now } }] };
  const rows = await Booking.find(filter)
    .sort({ startsAt: query.when === 'upcoming' ? 1 : -1, _id: 1 })
    .skip((query.page - 1) * query.limit)
    .limit(query.limit + 1)
    .lean();
  const page = toPage(rows, query);
  return { ...page, items: await toBookingViews(deps, page.items) };
}

export async function getMyBooking(deps: Deps, learnerId: string, bookingId: Types.ObjectId): Promise<BookingView> {
  const booking = await Booking.findOne({ _id: bookingId, learner: learnerId }).lean();
  if (!booking) throw notFound('Booking not found.');
  return (await toBookingViews(deps, [booking]))[0]!;
}

// ---------------------------------------------------------------------------------------------
// Refunds

interface Refunded {
  booking: BookingDoc;
  wallet?: WalletState;
}

/**
 * Ends a held booking with a refund (rule 6): the learner gets back exactly what they paid, the
 * voucher comes back (Q5) and the seat opens. A booking that isn't held any more is left alone.
 */
async function refundInSession(
  session: ClientSession,
  bookingId: Types.ObjectId,
  outcome: { status: 'cancelled' | 'declined'; by: CancelledBy; reason?: string },
  now: Date,
): Promise<Refunded | null> {
  const booking = await Booking.findOneAndUpdate(
    { _id: bookingId, status: 'confirmed', escrow: 'held' },
    {
      $set: {
        status: outcome.status,
        escrow: 'refunded',
        cancelledBy: outcome.by,
        ...(outcome.reason ? { cancelReason: outcome.reason } : {}),
        ...(outcome.status === 'declined' ? { declinedAt: now } : { cancelledAt: now }),
        refundedAt: now,
      },
    },
    { session, returnDocument: 'after' },
  ).lean();
  if (!booking) return null;

  await Slot.updateOne({ _id: booking.slot, bookedCount: { $gt: 0 } }, { $inc: { bookedCount: -1 } }, { session });
  if (booking.voucher?.item) await returnVoucher(session, booking.voucher.item, booking._id);
  const wallet =
    booking.paidHoney > 0
      ? await credit(
          session,
          {
            userId: booking.learner,
            type: 'booking_refund',
            key: `booking:${String(booking._id)}:refund`,
            ref: { kind: 'booking', id: booking._id },
            note: refundNote(outcome),
          },
          booking.paidHoney,
        )
      : undefined;
  return { booking, wallet };
}

function refundNote(outcome: { status: string; by: string }): string {
  if (outcome.by === 'learner') return 'Refund: you cancelled';
  if (outcome.by === 'system') return 'Refund: the session didn’t start';
  if (outcome.by === 'admin') return 'Refund: SkillHive stopped the session';
  return outcome.status === 'declined' ? 'Refund: the tutor declined' : 'Refund: the tutor cancelled';
}

async function announceRefunds(deps: Deps, refunds: Refunded[]): Promise<void> {
  const titles = await sessionTitles(refunds.map((r) => r.booking));
  for (const { booking, wallet } of refunds) {
    const payload = { bookingId: String(booking._id), slotId: String(booking.slot), status: booking.status };
    deps.realtime.toUser(String(booking.learner), 'booking:updated', payload);
    if (wallet) deps.realtime.toUser(String(booking.learner), 'wallet:updated', { wallet });
    deps.realtime.toUser(String(booking.tutor), 'booking:updated', payload);
    // The learner who cancelled already knows; everyone else is told why and that the Honey is back.
    if (booking.cancelledBy === 'learner') continue;
    const title = titles.get(String(booking.session)) ?? 'Your session';
    const when = formatWhen(booking.startsAt, deps.config.timezone);
    const because = (text: string) => (booking.cancelReason ? `${text}: ${booking.cancelReason.replace(/[.!?]+$/, '')}.` : `${text}.`);
    const why =
      booking.cancelledBy === 'system'
        ? `${title} (${when}) didn’t start.`
        : booking.cancelledBy === 'admin'
          ? because(`SkillHive stopped ${title} (${when})`)
          : booking.status === 'declined'
          ? because(`The tutor can’t take you for ${title} (${when})`)
          : because(`${title} (${when}) was cancelled by the tutor`);
    const refund = booking.paidHoney > 0 ? ` ${booking.paidHoney} Honey is back in your wallet.` : '';
    const voucher = booking.voucher?.item ? ' Your voucher is back too.' : '';
    await notify(deps, booking.learner, {
      type: 'booking.refunded',
      title: booking.status === 'declined' ? 'Booking declined' : 'Session cancelled',
      body: `${why}${refund}${voucher}`.trim(),
      data: { bookingId: String(booking._id) },
    });
  }
}

/** The learner cancels, up to CANCEL_WINDOW_HOURS before the start: full refund. */
export async function cancelMyBooking(deps: Deps, learnerId: string, bookingId: Types.ObjectId): Promise<BookingView> {
  const now = deps.now();
  const refunded = await withTransaction(async (session) => {
    const booking = await Booking.findOne({ _id: bookingId, learner: learnerId }).session(session).lean();
    if (!booking) throw notFound('Booking not found.');
    if (booking.status !== 'confirmed') throw conflict('booking_closed', `This booking is already ${booking.status}.`);
    const deadline = cancelDeadline(deps, booking.startsAt);
    if (now > deadline) {
      const hours = deps.config.business.bookings.cancelWindowHours;
      throw conflict('too_late_to_cancel', `Bookings can be cancelled up to ${hours} hours before the session.`, {
        deadline: deadline.toISOString(),
      });
    }
    const result = await refundInSession(session, booking._id, { status: 'cancelled', by: 'learner' }, now);
    if (!result) throw conflict('booking_changed', 'This booking just changed. Please reload it.');
    return result;
  });
  await announceRefunds(deps, [refunded]);
  return (await toBookingViews(deps, [refunded.booking]))[0]!;
}

/** The tutor turns one learner away before the session starts: full refund. */
export async function declineBooking(
  deps: Deps,
  tutorId: string,
  bookingId: Types.ObjectId,
  input: z.infer<typeof declineSchema>,
): Promise<SlotBookingView> {
  const now = deps.now();
  const refunded = await withTransaction(async (session) => {
    const booking = await Booking.findOne({ _id: bookingId, tutor: tutorId }).session(session).lean();
    if (!booking) throw notFound('Booking not found.');
    if (booking.status !== 'confirmed') throw conflict('booking_closed', `This booking is already ${booking.status}.`);
    if (booking.startsAt <= now) throw conflict('slot_started', 'The session has started, so bookings can’t be declined now.');
    const result = await refundInSession(session, booking._id, { status: 'declined', by: 'tutor', reason: input.reason }, now);
    if (!result) throw conflict('booking_changed', 'This booking just changed. Please reload it.');
    return result;
  });
  await announceRefunds(deps, [refunded]);
  return (await toSlotBookingViews([refunded.booking]))[0]!;
}

/**
 * Cancels a slot and refunds everyone booked on it: a scheduled slot by the tutor, or by the
 * system when the tutor never started it (Q2); a live one only by an admin stopping it (Phase 6),
 * which is audited in the same transaction. `tutorId` limits it to that tutor's slot.
 */
export async function cancelSlotWithRefunds(
  deps: Deps,
  input: { slotId: Types.ObjectId; tutorId?: string; by: 'tutor' | 'system' | 'admin'; reason?: string; audit?: AuditEntry },
): Promise<{ slot: SlotDoc; refunded: number }> {
  const now = deps.now();
  const { slot, refunds } = await withTransaction(async (session) => {
    const cancelled = await Slot.findOneAndUpdate(
      {
        _id: input.slotId,
        ...(input.tutorId ? { tutor: input.tutorId } : {}),
        status: input.by === 'admin' ? { $in: ['scheduled', 'live'] } : 'scheduled',
      },
      { $set: { status: 'cancelled', cancelledAt: now, ...(input.reason ? { cancelReason: input.reason } : {}) } },
      { session, returnDocument: 'after' },
    ).lean();
    if (!cancelled) {
      const existing = await Slot.findOne({ _id: input.slotId, ...(input.tutorId ? { tutor: input.tutorId } : {}) })
        .session(session)
        .lean();
      if (!existing) throw notFound('Slot not found.');
      throw conflict('slot_not_cancellable', `This slot is already ${existing.status}.`);
    }
    const booked = await Booking.find({ slot: cancelled._id, status: 'confirmed' }).select({ _id: 1 }).session(session).lean();
    const results: Refunded[] = [];
    for (const { _id } of booked) {
      const r = await refundInSession(session, _id, { status: 'cancelled', by: input.by, reason: input.reason }, now);
      if (r) results.push(r);
    }
    if (input.audit) {
      await recordAudit({ ...input.audit, details: { ...input.audit.details, refunded: results.length } }, session);
    }
    await refreshSessionPrice(cancelled.session, now, session);
    return { slot: cancelled, refunds: results };
  });
  await closeVideoRoom(deps, slot.roomName);
  await announceRefunds(deps, refunds);
  for (const { booking } of refunds) {
    deps.realtime.toUser(String(booking.learner), 'slot:cancelled', { slotId: String(slot._id), reason: input.reason });
  }
  if (slot.liveStartedAt) deps.realtime.toAdmins('slot:ended', { slotId: String(slot._id) });
  return { slot: (await Slot.findById(slot._id).lean()) ?? slot, refunded: refunds.length };
}

// ---------------------------------------------------------------------------------------------
// Completion: escrow to the tutor

/**
 * Ends a live slot: every held booking is completed and the tutor earns its full price (rule 6:
 * what the learner paid plus the voucher discount SkillHive funds), as cashable Honey. The tutor's
 * End button calls this, so do the auto-close job (Q3) and an admin ending a session (audited in
 * the same transaction). Afterwards the video room is closed.
 */
export async function completeSlot(
  deps: Deps,
  input: { slotId: Types.ObjectId; tutorId?: string; audit?: AuditEntry },
): Promise<{ slot: SlotDoc; completed: number; earnedHoney: number; wallet?: WalletState }> {
  const now = deps.now();
  const result = await withTransaction(async (session) => {
    const slot = await Slot.findOneAndUpdate(
      { _id: input.slotId, ...(input.tutorId ? { tutor: input.tutorId } : {}), status: 'live' },
      { $set: { status: 'completed', endedAt: now } },
      { session, returnDocument: 'after' },
    ).lean();
    if (!slot) {
      const existing = await Slot.findOne({ _id: input.slotId, ...(input.tutorId ? { tutor: input.tutorId } : {}) })
        .session(session)
        .lean();
      if (!existing) throw notFound('Slot not found.');
      throw conflict('slot_not_live', `Only a live session can be ended; this one is ${existing.status}.`);
    }
    const ts = await TutoringSession.findById(slot.session).select({ title: 1 }).session(session).lean();
    const held = await Booking.find({ slot: slot._id, status: 'confirmed', escrow: 'held' }).session(session).lean();

    const { xpPerSessionLearned, xpPerSessionTaught } = deps.config.business;
    let wallet: WalletState | undefined;
    let earnedHoney = 0;
    const completed: BookingDoc[] = [];
    const levelUps: (LevelUp | null)[] = [];
    for (const booking of held) {
      const done = await Booking.updateOne(
        { _id: booking._id, status: 'confirmed', escrow: 'held' },
        { $set: { status: 'completed', escrow: 'released', completedAt: now, releasedAt: now } },
        { session },
      );
      if (done.modifiedCount === 0) continue;
      completed.push(booking);
      await User.updateOne({ _id: booking.learner }, { $inc: { sessionsAttended: 1 } }, { session });
      if (xpPerSessionLearned > 0) levelUps.push((await addXp(deps, session, booking.learner, xpPerSessionLearned)).levelUp);
      wallet = await credit(
        session,
        {
          userId: slot.tutor,
          type: 'earning',
          key: `booking:${String(booking._id)}:earning`,
          ref: { kind: 'booking', id: booking._id },
          note: `${ts?.title ?? 'Session'}, ${formatWhen(slot.startsAt, deps.config.timezone)}`,
        },
        booking.priceHoney,
        { cashable: true },
      );
      earnedHoney += booking.priceHoney;
    }
    if (completed.length > 0) {
      await User.updateOne({ _id: slot.tutor }, { $inc: { 'tutorProfile.sessionsDone': 1 } }, { session });
      await TutoringSession.updateOne({ _id: slot.session }, { $inc: { completedCount: 1 } }, { session });
      if (xpPerSessionTaught > 0) levelUps.push((await addXp(deps, session, slot.tutor, xpPerSessionTaught)).levelUp);
    }
    if (input.audit) {
      await recordAudit({ ...input.audit, details: { ...input.audit.details, completed: completed.length, earnedHoney } }, session);
    }
    await refreshSessionPrice(slot.session, now, session);
    return { slot, title: ts?.title ?? 'Your session', completed, earnedHoney, wallet, levelUps };
  });

  const tutorId = String(result.slot.tutor);
  const slotId = String(result.slot._id);
  await closeVideoRoom(deps, result.slot.roomName);
  deps.realtime.toUser(tutorId, 'slot:ended', { slotId });
  deps.realtime.toAdmins('slot:ended', { slotId });
  if (result.wallet) deps.realtime.toUser(tutorId, 'wallet:updated', { wallet: result.wallet });
  for (const b of result.completed) {
    deps.realtime.toUser(String(b.learner), 'slot:ended', { slotId });
    await notify(deps, b.learner, {
      type: 'review.request',
      title: `How was ${result.title}?`,
      body: 'Leave a review to help other learners pick a tutor.',
      data: { bookingId: String(b._id), slotId },
    });
    await track(deps, b.learner, 'session_attended');
  }
  if (result.completed.length > 0) {
    await notify(deps, tutorId, {
      type: 'session.completed',
      title: `You earned ${result.earnedHoney} Honey`,
      body: `${result.title} is done: ${result.earnedHoney} Honey is in your wallet, ready to cash out.`,
      data: { slotId },
    });
    await track(deps, tutorId, 'session_taught');
  }
  await announceLevelUps(deps, result.levelUps);
  return { slot: result.slot, completed: result.completed.length, earnedHoney: result.earnedHoney, wallet: result.wallet };
}

// ---------------------------------------------------------------------------------------------
// Tutor views

export interface SlotBookingView {
  id: string;
  status: BookingStatus;
  learner: PublicUser | null;
  priceHoney: number;
  createdAt: string;
  cancelledBy?: string;
  cancelReason?: string;
  cancelledAt?: string;
  declinedAt?: string;
}

async function toSlotBookingViews(bookings: BookingDoc[]): Promise<SlotBookingView[]> {
  const learners = new Map(
    (await User.find({ _id: { $in: bookings.map((b) => b.learner) } }).select(TUTOR_PUBLIC_FIELDS).lean()).map((u) => [String(u._id), u]),
  );
  return bookings.map((b) => {
    const learner = learners.get(String(b.learner));
    return {
      id: String(b._id),
      status: b.status,
      learner: learner ? toPublicUser(learner) : null,
      // The tutor earns the full price; whether the learner used a voucher is their business.
      priceHoney: b.priceHoney,
      createdAt: b.createdAt.toISOString(),
      cancelledBy: b.cancelledBy ?? undefined,
      cancelReason: b.cancelReason ?? undefined,
      cancelledAt: b.cancelledAt?.toISOString(),
      declinedAt: b.declinedAt?.toISOString(),
    };
  });
}

/** Who booked one of the tutor's slots (confirmed first, then the rest, newest first). */
export async function listSlotBookings(tutorId: string, slotId: Types.ObjectId) {
  const slot = await Slot.findOne({ _id: slotId, tutor: tutorId }).lean();
  if (!slot) throw notFound('Slot not found.');
  const bookings = await Booking.find({ slot: slot._id }).sort({ createdAt: -1 }).lean();
  const ordered = [...bookings.filter((b) => b.status !== 'cancelled' && b.status !== 'declined'), ...bookings.filter((b) => b.status === 'cancelled' || b.status === 'declined')];
  return { slot: toSlotView(slot), bookings: await toSlotBookingViews(ordered) };
}

/** Honey learners paid for the tutor's sessions that haven't happened yet (held until completion). */
export async function incomingHoney(tutorId: string): Promise<number> {
  const [row] = await Booking.aggregate<{ total: number }>([
    { $match: { tutor: new Types.ObjectId(tutorId), status: 'confirmed', escrow: 'held' } },
    { $group: { _id: null, total: { $sum: '$priceHoney' } } },
  ]);
  return row?.total ?? 0;
}

// ---------------------------------------------------------------------------------------------
// Jobs

/**
 * Every 5 minutes (Q2, Q3): a slot whose end time passed without the tutor going live is
 * cancelled and everyone refunded; a live slot nobody ended is completed AUTO_COMPLETE_AFTER_HOURS
 * after its end, paying the tutor.
 */
export async function autoCloseSlots(deps: Deps): Promise<{ cancelled: number; completed: number }> {
  const now = deps.now();
  let cancelled = 0;
  let completed = 0;

  const neverStarted = await Slot.find({ status: 'scheduled', endsAt: { $lte: now } }).select({ _id: 1 }).limit(200).lean();
  for (const { _id } of neverStarted) {
    try {
      await cancelSlotWithRefunds(deps, { slotId: _id, by: 'system', reason: 'The tutor didn’t start this session.' });
      cancelled += 1;
    } catch (err) {
      deps.logger.warn({ err, slotId: String(_id) }, 'auto-cancel failed');
    }
  }

  const graceMs = deps.config.business.bookings.autoCompleteAfterHours * HOUR;
  const neverEnded = await Slot.find({ status: 'live', endsAt: { $lte: new Date(now.getTime() - graceMs) } }).select({ _id: 1 }).limit(200).lean();
  for (const { _id } of neverEnded) {
    try {
      await completeSlot(deps, { slotId: _id });
      completed += 1;
    } catch (err) {
      deps.logger.warn({ err, slotId: String(_id) }, 'auto-complete failed');
    }
  }
  return { cancelled, completed };
}

const REMINDER_MINUTES = 15;

/**
 * Every minute: tells the tutor and every booked learner 15 minutes before a slot starts, once,
 * live and in their notifications.
 */
export async function sendReminders(deps: Deps): Promise<number> {
  const now = deps.now();
  const soon = await Slot.find({
    status: 'scheduled',
    bookedCount: { $gt: 0 },
    reminderSentAt: null,
    startsAt: { $gt: now, $lte: new Date(now.getTime() + REMINDER_MINUTES * 60_000) },
  })
    .limit(500)
    .lean();
  let sent = 0;
  for (const slot of soon) {
    const claimed = await Slot.updateOne({ _id: slot._id, reminderSentAt: null }, { $set: { reminderSentAt: now } });
    if (claimed.modifiedCount === 0) continue; // another run got it
    const ts = await TutoringSession.findById(slot.session).select({ title: 1 }).lean();
    const learners = await Booking.find({ slot: slot._id, status: 'confirmed' }).select({ learner: 1 }).lean();
    const payload = { slotId: String(slot._id), sessionTitle: ts?.title, startsAt: slot.startsAt.toISOString() };
    deps.realtime.toUser(String(slot.tutor), 'slot:reminder', payload);
    for (const { learner } of learners) deps.realtime.toUser(String(learner), 'slot:reminder', payload);
    const time = formatWhen(slot.startsAt, deps.config.timezone);
    await notify(deps, [slot.tutor, ...learners.map((b) => b.learner)], {
      type: 'slot.reminder',
      title: 'Starting in 15 minutes',
      body: `${ts?.title ?? 'Your session'} starts ${time}.${slot.mode === 'face_to_face' && slot.venue ? ` Venue: ${slot.venue}.` : ''}`,
      data: { slotId: String(slot._id) },
    });
    sent += 1;
  }
  return sent;
}

/** "Tue, Dec 8, 10:00 AM" on the business clock. */
export function formatWhen(at: Date, timeZone: string): string {
  return new Intl.DateTimeFormat('en-US', { timeZone, weekday: 'short', month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit' }).format(at);
}

/** The learner's unused vouchers. */
export async function myVouchers(learnerId: string): Promise<VoucherView[]> {
  return (await ownedVouchers(learnerId)).map(toVoucherView);
}
