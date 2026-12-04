import { model, Schema, type InferSchemaType, type Types } from 'mongoose';

/** A hive in the honeycomb category picker (v1 categories). */
const categorySchema = new Schema(
  {
    slug: { type: String, required: true, lowercase: true, trim: true },
    name: { type: String, required: true, trim: true, maxlength: 60 },
    description: { type: String, trim: true, maxlength: 300 },
    // An icon name the apps know (e.g. "code", "calculate"); unknown names fall back to a hexagon.
    icon: { type: String, trim: true, default: 'hexagon' },
    color: { type: String, trim: true, match: /^#[0-9A-Fa-f]{6}$/, default: '#F7A21B' },
    sortOrder: { type: Number, default: 0 },
    active: { type: Boolean, default: true },
    legacy: { v1CategoryId: { type: Number } },
  },
  { collection: 'categories', timestamps: true },
);

categorySchema.index({ slug: 1 }, { unique: true });
categorySchema.index({ active: 1, sortOrder: 1 });

export type CategoryDoc = InferSchemaType<typeof categorySchema> & { _id: Types.ObjectId };
export const Category = model('Category', categorySchema);
