import { model, Schema, type InferSchemaType, type Types } from 'mongoose';

export const MESSAGE_KINDS = ['text', 'session_request', 'system'] as const;
export type MessageKind = (typeof MESSAGE_KINDS)[number];

export const SESSION_REQUEST_STATUSES = ['pending', 'accepted', 'declined'] as const;

/**
 * One HiveChat message. Saved before it is sent to anyone, so nothing is lost on a bad
 * connection; the app's `clientId` makes a retried send return the same message.
 */
const messageSchema = new Schema(
  {
    conversation: { type: Schema.Types.ObjectId, ref: 'Conversation', required: true },
    sender: { type: Schema.Types.ObjectId, ref: 'User', required: true },
    /** Written by an admin answering a support conversation (Phase 7). */
    fromSupport: { type: Boolean },
    kind: { type: String, enum: MESSAGE_KINDS, default: 'text' },
    body: { type: String, trim: true, maxlength: 2000, default: '' },
    sessionRequest: {
      topic: { type: String, trim: true, maxlength: 120 },
      preferredTime: { type: String, trim: true, maxlength: 120 },
      status: { type: String, enum: SESSION_REQUEST_STATUSES },
      respondedAt: { type: Date },
    },
    clientId: { type: String, required: true, maxlength: 64 },
    readBy: { type: [{ type: Schema.Types.ObjectId, ref: 'User' }], default: [] },
  },
  { collection: 'messages', timestamps: true },
);

messageSchema.index({ conversation: 1, _id: -1 });
messageSchema.index({ sender: 1, clientId: 1 }, { unique: true });

export type MessageDoc = InferSchemaType<typeof messageSchema> & { _id: Types.ObjectId; createdAt: Date };
export const Message = model('Message', messageSchema);
