import { model, Schema, type InferSchemaType, type Types } from 'mongoose';
import { wholeNumber } from './common.js';

/**
 * One user's count for one mission in one period ("D2026-12-04" or "W2026-11-30", the Monday).
 * Completed when the count reaches the target; the reward is paid once, when claimed
 * (claimedAt moves from null to a date in the same transaction that pays it).
 */
const missionProgressSchema = new Schema(
  {
    user: { type: Schema.Types.ObjectId, ref: 'User', required: true },
    mission: { type: Schema.Types.ObjectId, ref: 'Mission', required: true },
    periodKey: { type: String, required: true },
    count: wholeNumber(0),
    completedAt: { type: Date, default: null },
    claimedAt: { type: Date, default: null },
  },
  { collection: 'missionProgress', timestamps: true },
);

missionProgressSchema.index({ user: 1, mission: 1, periodKey: 1 }, { unique: true });
missionProgressSchema.index({ user: 1, periodKey: 1 });

export type MissionProgressDoc = InferSchemaType<typeof missionProgressSchema> & { _id: Types.ObjectId };
export const MissionProgress = model('MissionProgress', missionProgressSchema);
