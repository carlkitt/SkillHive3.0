import { model, Schema, type InferSchemaType, type Types } from 'mongoose';

/**
 * A learner following a tutor, to hear about their new sessions and times. Unfollowing sets
 * `active: false` rather than deleting, so following again doesn't tell the tutor a second time.
 * The tutor's `tutorProfile.followerCount` changes in the same transaction as `active`.
 */
const followSchema = new Schema(
  {
    follower: { type: Schema.Types.ObjectId, ref: 'User', required: true },
    tutor: { type: Schema.Types.ObjectId, ref: 'User', required: true },
    active: { type: Boolean, default: true },
    /** Off = still following (the posts show in Following) but no notifications. */
    notify: { type: Boolean, default: true },
    /** When this person last started following (set again on a re-follow). */
    followedAt: { type: Date, required: true },
  },
  { collection: 'follows', timestamps: true },
);

followSchema.index({ follower: 1, tutor: 1 }, { unique: true });
// Who to tell when a tutor posts.
followSchema.index({ tutor: 1, active: 1, notify: 1 });
// "Following" in the app, newest first; also the Following tab of the feed.
followSchema.index({ follower: 1, active: 1, followedAt: -1, _id: -1 });

export type FollowDoc = InferSchemaType<typeof followSchema> & { _id: Types.ObjectId; createdAt: Date };
export const Follow = model('Follow', followSchema);
