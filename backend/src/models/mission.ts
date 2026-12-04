import { model, Schema, type InferSchemaType, type Types } from 'mongoose';
import { wholeNumber } from './common.js';

/** Things people do that missions count. The server records them; the app can't. */
export const MISSION_EVENTS = [
  'login',
  'booking_made',
  'session_attended',
  'session_taught',
  'message_sent',
  'review_posted',
  'leaderboard_viewed',
  'friend_referred',
] as const;
export type MissionEvent = (typeof MISSION_EVENTS)[number];

export const MISSION_PERIODS = ['daily', 'weekly'] as const;
export type MissionPeriod = (typeof MISSION_PERIODS)[number];

/**
 * A daily or weekly mission: do `event` `target` times in the period, then claim the reward.
 * Daily missions reset at midnight, weekly ones on Monday (Asia/Manila). `audience: tutor`
 * missions are shown to tutors only.
 */
const missionSchema = new Schema(
  {
    key: { type: String, required: true, trim: true },
    title: { type: String, required: true, trim: true, maxlength: 80 },
    period: { type: String, enum: MISSION_PERIODS, required: true },
    event: { type: String, enum: MISSION_EVENTS, required: true },
    target: { ...wholeNumber(1), min: 1 },
    rewardPoints: wholeNumber(0),
    rewardXp: wholeNumber(0),
    audience: { type: String, enum: ['all', 'tutor'], default: 'all' },
    active: { type: Boolean, default: true },
    sortOrder: wholeNumber(0),
  },
  { collection: 'missions', timestamps: true },
);

missionSchema.index({ key: 1 }, { unique: true });
missionSchema.index({ active: 1, event: 1 });

export type MissionDoc = InferSchemaType<typeof missionSchema> & { _id: Types.ObjectId };
export const Mission = model('Mission', missionSchema);
