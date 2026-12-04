import { model, Schema, type InferSchemaType, type Types } from 'mongoose';

export const CONVERSATION_TYPES = ['direct', 'support'] as const;
export type ConversationType = (typeof CONVERSATION_TYPES)[number];

/** Key in `unread` for messages a support conversation's admins haven't read yet (Phase 7). */
export const SUPPORT_UNREAD_KEY = 'support';

/**
 * A HiveChat thread. Direct: two people, one conversation per pair (`key` "direct:<a>:<b>",
 * IDs sorted). Support: one learner and SkillHive's admins ("Chat with SkillHive"), one per user.
 * Only participants can read or write it; everyone else gets 404.
 */
const conversationSchema = new Schema(
  {
    type: { type: String, enum: CONVERSATION_TYPES, required: true },
    key: { type: String, required: true },
    participants: { type: [{ type: Schema.Types.ObjectId, ref: 'User' }], required: true },
    lastMessage: {
      id: { type: Schema.Types.ObjectId },
      sender: { type: Schema.Types.ObjectId },
      kind: { type: String },
      preview: { type: String },
      at: { type: Date },
    },
    /** Unread messages per participant ID (and "support" for the admins). */
    unread: { type: Map, of: Number, default: {} },
    lastActivityAt: { type: Date, required: true },
  },
  { collection: 'conversations', timestamps: true },
);

conversationSchema.index({ key: 1 }, { unique: true });
conversationSchema.index({ participants: 1, lastActivityAt: -1 });
conversationSchema.index({ type: 1, lastActivityAt: -1 });

export type ConversationDoc = InferSchemaType<typeof conversationSchema> & { _id: Types.ObjectId; createdAt: Date };
export const Conversation = model('Conversation', conversationSchema);
