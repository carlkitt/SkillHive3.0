import { model, Schema, type InferSchemaType, type Types } from 'mongoose';
import { wholeNumber } from './common.js';

export const BOOKING_STATUSES = ['confirmed', 'completed', 'declined', 'cancelled'] as const;
export type BookingStatus = (typeof BOOKING_STATUSES)[number];

export const ESCROW_STATES = ['held', 'released', 'refunded'] as const;
export type EscrowState = (typeof ESCROW_STATES)[number];

/** system: the tutor never started (Q2) · admin: SkillHive stopped a session (Phase 6). */
export const CANCELLED_BY = ['learner', 'tutor', 'system', 'admin'] as const;
export type CancelledBy = (typeof CANCELLED_BY)[number];

/**
 * One learner's seat in one slot (proposal: "one booking, one document"): the Honey price
 * before and after the voucher, and where that Honey is. It stays held (escrow) until the
 * session ends, then goes to the tutor, or back to the learner on a refund.
 */
const bookingSchema = new Schema(
  {
    learner: { type: Schema.Types.ObjectId, ref: 'User', required: true },
    slot: { type: Schema.Types.ObjectId, ref: 'Slot', required: true },
    session: { type: Schema.Types.ObjectId, ref: 'TutoringSession', required: true },
    tutor: { type: Schema.Types.ObjectId, ref: 'User', required: true },
    // Copied from the slot: a booked slot's time can't change, so these stay true.
    startsAt: { type: Date, required: true },
    endsAt: { type: Date, required: true },

    status: { type: String, enum: BOOKING_STATUSES, default: 'confirmed' },
    escrow: { type: String, enum: ESCROW_STATES, default: 'held' },
    /** The topic's (slot's) price when booked; the tutor earns all of it (SkillHive funds vouchers). */
    priceHoney: { ...wholeNumber(0), min: 1 },
    discountHoney: wholeNumber(0),
    /** What the learner paid: price − discount. Refunds return exactly this. */
    paidHoney: wholeNumber(0),
    voucher: {
      item: { type: Schema.Types.ObjectId, ref: 'InventoryItem' },
      name: { type: String },
      code: { type: String },
    },

    cancelledBy: { type: String, enum: CANCELLED_BY },
    cancelReason: { type: String, trim: true, maxlength: 300 },
    cancelledAt: { type: Date },
    declinedAt: { type: Date },
    completedAt: { type: Date },
    refundedAt: { type: Date },
    releasedAt: { type: Date },
  },
  { collection: 'bookings', timestamps: true },
);

// One active seat per learner per slot (a cancelled booking doesn't block booking again).
bookingSchema.index({ slot: 1, learner: 1 }, { unique: true, partialFilterExpression: { status: 'confirmed' } });
bookingSchema.index({ learner: 1, startsAt: 1 });
bookingSchema.index({ tutor: 1, status: 1 });
bookingSchema.index({ slot: 1, status: 1 });

export type BookingDoc = InferSchemaType<typeof bookingSchema> & { _id: Types.ObjectId; createdAt: Date };
export const Booking = model('Booking', bookingSchema);
