import { model, Schema, type InferSchemaType, type Types } from 'mongoose';
import { wholeNumber } from './common.js';

/**
 * A learner's review of a completed booking: one per booking. "Helpful" votes are stored inside
 * the review (who voted, and the count for sorting).
 */
const reviewSchema = new Schema(
  {
    booking: { type: Schema.Types.ObjectId, ref: 'Booking', required: true },
    session: { type: Schema.Types.ObjectId, ref: 'TutoringSession', required: true },
    tutor: { type: Schema.Types.ObjectId, ref: 'User', required: true },
    learner: { type: Schema.Types.ObjectId, ref: 'User', required: true },
    rating: {
      type: Number,
      required: true,
      min: 1,
      max: 5,
      validate: { validator: Number.isInteger, message: 'rating must be a whole number' },
    },
    comment: { type: String, trim: true, maxlength: 1000, default: '' },
    helpful: { type: [{ type: Schema.Types.ObjectId, ref: 'User' }], default: [] },
    helpfulCount: wholeNumber(0),

    // Hidden by an admin (FEED_PLAN F7): left out of every list and of the ratings.
    hiddenAt: { type: Date },
    hiddenBy: { type: Schema.Types.ObjectId, ref: 'User' },
    hiddenReason: { type: String, trim: true, maxlength: 300 },
  },
  { collection: 'reviews', timestamps: true },
);

reviewSchema.index({ booking: 1 }, { unique: true });
reviewSchema.index({ session: 1, createdAt: -1 });
reviewSchema.index({ session: 1, helpfulCount: -1, createdAt: -1 });
reviewSchema.index({ tutor: 1, createdAt: -1 });

export type ReviewDoc = InferSchemaType<typeof reviewSchema> & { _id: Types.ObjectId; createdAt: Date };
export const Review = model('Review', reviewSchema);
