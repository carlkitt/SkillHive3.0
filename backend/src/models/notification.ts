import { model, Schema, type InferSchemaType, type Types } from 'mongoose';

/**
 * One entry in a user's notification list (bookings, payments, reminders, missions, levels).
 * Pushed live with `notification:new` while the app is open; push to a closed app is Q1 (later).
 */
const notificationSchema = new Schema(
  {
    user: { type: Schema.Types.ObjectId, ref: 'User', required: true },
    type: { type: String, required: true },
    title: { type: String, required: true, maxlength: 120 },
    body: { type: String, default: '', maxlength: 500 },
    /** What the app opens on tap, e.g. { bookingId } or { missionId }. IDs as strings. */
    data: { type: Schema.Types.Mixed, default: {} },
    readAt: { type: Date },
  },
  { collection: 'notifications', timestamps: true },
);

notificationSchema.index({ user: 1, _id: -1 });
notificationSchema.index({ user: 1, readAt: 1 });

export type NotificationDoc = InferSchemaType<typeof notificationSchema> & { _id: Types.ObjectId; createdAt: Date };
export const Notification = model('Notification', notificationSchema);
