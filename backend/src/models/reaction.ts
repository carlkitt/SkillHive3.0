import { model, Schema, type InferSchemaType, type Types } from 'mongoose';

/** Facebook-style reactions to a session post. No "angry": criticism belongs in reviews (FEED_PLAN F3). */
export const REACTION_KINDS = ['like', 'love', 'haha', 'wow', 'sad'] as const;
export type ReactionKind = (typeof REACTION_KINDS)[number];

/**
 * One person's reaction to a session: at most one each, which they can change or remove. The
 * session keeps a count per kind (`reactions`, `reactionTotal`), changed in the same transaction.
 */
const reactionSchema = new Schema(
  {
    session: { type: Schema.Types.ObjectId, ref: 'TutoringSession', required: true },
    user: { type: Schema.Types.ObjectId, ref: 'User', required: true },
    kind: { type: String, enum: REACTION_KINDS, required: true },
  },
  { collection: 'reactions', timestamps: true },
);

reactionSchema.index({ session: 1, user: 1 }, { unique: true });
// "Who reacted", all kinds or one, newest first.
reactionSchema.index({ session: 1, updatedAt: -1, _id: -1 });
reactionSchema.index({ session: 1, kind: 1, updatedAt: -1, _id: -1 });

export type ReactionDoc = InferSchemaType<typeof reactionSchema> & { _id: Types.ObjectId; createdAt: Date; updatedAt: Date };
export const Reaction = model('Reaction', reactionSchema);
