import { model, Schema, type InferSchemaType, type Types } from 'mongoose';

/**
 * Every PayMongo webhook event we handled, by its event ID. PayMongo may deliver an event more
 * than once; the unique index makes the second delivery a no-op.
 */
const webhookEventSchema = new Schema(
  {
    provider: { type: String, required: true, default: 'paymongo' },
    eventId: { type: String, required: true },
    type: { type: String, required: true },
    livemode: { type: Boolean },
    processedAt: { type: Date, default: () => new Date() },
  },
  { collection: 'webhookEvents' },
);

webhookEventSchema.index({ provider: 1, eventId: 1 }, { unique: true });

export type WebhookEventDoc = InferSchemaType<typeof webhookEventSchema> & { _id: Types.ObjectId };
export const WebhookEvent = model('WebhookEvent', webhookEventSchema);
