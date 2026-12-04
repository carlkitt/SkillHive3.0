import { model, Schema, type InferSchemaType, type Types } from 'mongoose';

export const POINTS_REASONS = ['mission', 'shop', 'referral', 'admin', 'opening_balance'] as const;
export type PointsReason = (typeof POINTS_REASONS)[number];

/**
 * Every change to a user's points (earned from missions, spent in the shop), with the balance
 * after it. Points are separate from Honey: points buy shop items, Honey buys sessions. The
 * monthly leaderboard ("Hive") sums the positive lines of the month.
 */
const pointsEntrySchema = new Schema(
  {
    user: { type: Schema.Types.ObjectId, ref: 'User', required: true },
    delta: {
      type: Number,
      required: true,
      validate: { validator: (v: number) => Number.isInteger(v) && v !== 0, message: 'delta must be a whole number, not 0' },
    },
    reason: { type: String, enum: POINTS_REASONS, required: true },
    ref: {
      kind: { type: String },
      id: { type: Schema.Types.ObjectId },
    },
    note: { type: String, trim: true, maxlength: 200 },
    balanceAfter: { type: Number, required: true, min: 0 },
    idempotencyKey: { type: String, required: true },
  },
  { collection: 'pointsLedger', timestamps: true },
);

pointsEntrySchema.index({ idempotencyKey: 1 }, { unique: true });
pointsEntrySchema.index({ user: 1, createdAt: -1 });
pointsEntrySchema.index({ createdAt: 1, user: 1 });

export type PointsEntryDoc = InferSchemaType<typeof pointsEntrySchema> & { _id: Types.ObjectId; createdAt: Date };
export const PointsEntry = model('PointsEntry', pointsEntrySchema);
