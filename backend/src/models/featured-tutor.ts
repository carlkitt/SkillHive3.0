import { model, Schema, type InferSchemaType, type Types } from 'mongoose';

/**
 * A tutor an admin pinned to a category's featured row (v1 featured_tutors). When a category has
 * no active picks, featured tutors are chosen automatically by rating × sessions done.
 */
const featuredTutorSchema = new Schema(
  {
    category: { type: Schema.Types.ObjectId, ref: 'Category', required: true },
    tutor: { type: Schema.Types.ObjectId, ref: 'User', required: true },
    sortOrder: { type: Number, default: 0 },
    active: { type: Boolean, default: true },
    // Optional window, e.g. a tutor featured for exam week only.
    startsAt: { type: Date },
    endsAt: { type: Date },
  },
  { collection: 'featuredTutors', timestamps: true },
);

featuredTutorSchema.index({ category: 1, tutor: 1 }, { unique: true });
featuredTutorSchema.index({ category: 1, active: 1, sortOrder: 1 });

export type FeaturedTutorDoc = InferSchemaType<typeof featuredTutorSchema> & { _id: Types.ObjectId };
export const FeaturedTutor = model('FeaturedTutor', featuredTutorSchema);
