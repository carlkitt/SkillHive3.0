import { model, Schema, type InferSchemaType, type Types } from 'mongoose';
import { wholeNumber } from './common.js';

export const SLOT_STATUSES = ['scheduled', 'live', 'completed', 'cancelled'] as const;
export type SlotStatus = (typeof SLOT_STATUSES)[number];

/** Online slots meet in the app's video call (up to VIDEO_CALL_MAX_PEOPLE); face-to-face ones at a venue. */
export const SLOT_MODES = ['online', 'face_to_face'] as const;
export type SlotMode = (typeof SLOT_MODES)[number];

/**
 * One dated time of a session ("Tue, Dec 8, 10:00 to 11:00 AM", 3 seats), replacing v1's
 * weekly available_times. The app calls it a topic: what it covers, and its own price. A
 * tutor's open slots never overlap (checked under a per-tutor lock). Seats are taken with
 * `bookedCount < capacity` in the update filter (Phase 4).
 */
const slotSchema = new Schema(
  {
    session: { type: Schema.Types.ObjectId, ref: 'TutoringSession', required: true },
    tutor: { type: Schema.Types.ObjectId, ref: 'User', required: true },
    startsAt: { type: Date, required: true },
    endsAt: { type: Date, required: true },
    /** The topic's title, e.g. "Loops and functions". */
    topic: { type: String, trim: true, maxlength: 200 },
    /** What learners cover in this topic and walk away with. */
    description: { type: String, trim: true, maxlength: 500 },
    /**
     * What one seat costs, in whole Honey: each topic has its own. A booking keeps the price it was
     * made at. Absent only on slots opened before topics had prices; those cost the session's price.
     */
    priceHoney: {
      type: Number,
      min: 1,
      validate: { validator: Number.isInteger, message: 'priceHoney must be a whole number' },
    },
    mode: { type: String, enum: SLOT_MODES, default: 'online', required: true },
    venue: { type: String, trim: true, maxlength: 120 }, // face-to-face only, e.g. "Room 301, CCS Building"
    capacity: { ...wholeNumber(1), min: 1 },
    bookedCount: wholeNumber(0),
    status: { type: String, enum: SLOT_STATUSES, default: 'scheduled' },

    // Live sessions (Phase 6). Only online slots get a video room.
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
