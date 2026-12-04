import { model, Schema, type InferSchemaType, type Types } from 'mongoose';
import { wholeNumber } from './common.js';

/**
 * What a tutor offers ("Java Fundamentals", 95 Honey). Learners book one of its dated slots.
 * Collection "sessions"; called TutoringSession in code so it isn't confused with a MongoDB
 * client session (transactions).
 */
const tutoringSessionSchema = new Schema(
  {
    tutor: { type: Schema.Types.ObjectId, ref: 'User', required: true },
    category: { type: Schema.Types.ObjectId, ref: 'Category', required: true },
    title: { type: String, required: true, trim: true, maxlength: 80 },
    description: { type: String, trim: true, maxlength: 2000, default: '' },
    skills: { type: [{ type: String, trim: true, maxlength: 40 }], default: [] },
    // The price learners pay per slot, in whole Honey. A booking keeps the price it was made at.
    priceHoney: {
      type: Number,
      required: true,
      min: 1,
      validate: { validator: Number.isInteger, message: 'priceHoney must be a whole number' },
    },

    // Kept up to date by reviews and completed slots (Phase 5 / Phase 4).
    ratingAvg: { type: Number, min: 0, max: 5 },
    ratingCount: wholeNumber(0),
    completedCount: wholeNumber(0),

    active: { type: Boolean, default: true },
    // Normalised title, skills, description and tutor name, for partial-word search. Internal.
    searchText: { type: String, default: '', select: false },
    legacy: { v1SessionId: { type: Number } },
  },
  { collection: 'sessions', timestamps: true },
);

tutoringSessionSchema.index({ category: 1, active: 1 });
tutoringSessionSchema.index({ tutor: 1, active: 1 });

export type TutoringSessionDoc = InferSchemaType<typeof tutoringSessionSchema> & {
  _id: Types.ObjectId;
  createdAt: Date;
};
export const TutoringSession = model('TutoringSession', tutoringSessionSchema);
