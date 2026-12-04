import { model, Schema, type InferSchemaType, type Types } from 'mongoose';
import { wholeNumber } from './common.js';

export const SLOT_STATUSES = ['scheduled', 'live', 'completed', 'cancelled'] as const;
export type SlotStatus = (typeof SLOT_STATUSES)[number];

/**
 * One dated time of a session ("Tue, Dec 8, 10:00 to 11:00 AM", 3 seats), replacing v1's
 * weekly available_times. A tutor's open slots never overlap (checked under a per-tutor lock).
 * Seats are taken with `bookedCount < capacity` in the update filter (Phase 4).
 */
const slotSchema = new Schema(
  {
    session: { type: Schema.Types.ObjectId, ref: 'TutoringSession', required: true },
    tutor: { type: Schema.Types.ObjectId, ref: 'User', required: true },
    startsAt: { type: Date, required: true },
    endsAt: { type: Date, required: true },
    topic: { type: String, trim: true, maxlength: 200 },
    capacity: { ...wholeNumber(1), min: 1 },
    bookedCount: wholeNumber(0),
    status: { type: String, enum: SLOT_STATUSES, default: 'scheduled' },

    // Live sessions (Phase 6).
    roomName: { type: String },
    liveStartedAt: { type: Date },
    endedAt: { type: Date },
    reminderSentAt: { type: Date },

    cancelledAt: { type: Date },
    cancelReason: { type: String, trim: true, maxlength: 300 },
  },
  { collection: 'slots', timestamps: true },
);

slotSchema.index({ tutor: 1, startsAt: 1 });
slotSchema.index({ session: 1, startsAt: 1 });
slotSchema.index({ status: 1, startsAt: 1 });

export type SlotDoc = InferSchemaType<typeof slotSchema> & { _id: Types.ObjectId };
export const Slot = model('Slot', slotSchema);
