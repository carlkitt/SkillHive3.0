import { model, Schema, type InferSchemaType, type Types } from 'mongoose';
import { wholeNumber } from './common.js';

export const PAYMENT_STATUSES = ['awaiting_gcash', 'honey_added', 'failed', 'expired'] as const;
export type PaymentStatus = (typeof PAYMENT_STATUSES)[number];

/**
 * One GCash top-up through PayMongo ("TU-20261204-7KQ2XM": ₱100 → 95 Honey). Honey is added
 * exactly once: only a move to `honey_added` credits, and the ledger key `topup:<reference>` is
 * unique (BUILD_PLAN §7 rule 4). A late payment still lands after `expired` or `failed`, because
 * PayMongo keeps a GCash checkout open for 4 hours.
 */
const paymentSchema = new Schema(
  {
    user: { type: Schema.Types.ObjectId, ref: 'User', required: true },
    reference: { type: String, required: true },
    pesoCentavos: { ...wholeNumber(0), min: 1 },
    honey: { ...wholeNumber(0), min: 1 },
    status: { type: String, enum: PAYMENT_STATUSES, default: 'awaiting_gcash' },
    paymongo: {
      intentId: { type: String },
      paymentMethodId: { type: String },
      paymentId: { type: String },
      livemode: { type: Boolean },
    },
    checkoutUrl: { type: String },
    expiresAt: { type: Date, required: true },
    // When PayMongo was last asked about this top-up (reconcile job and the app's status check).
    lastCheckedAt: { type: Date },
    honeyAddedAt: { type: Date },
    failedAt: { type: Date },
    failureReason: { type: String, trim: true, maxlength: 300 },
  },
  { collection: 'payments', timestamps: true },
);

paymentSchema.index({ reference: 1 }, { unique: true });
paymentSchema.index(
  { 'paymongo.intentId': 1 },
  { unique: true, partialFilterExpression: { 'paymongo.intentId': { $type: 'string' } } },
);
paymentSchema.index({ status: 1, createdAt: 1 });
paymentSchema.index({ user: 1, createdAt: -1 });

export type PaymentDoc = InferSchemaType<typeof paymentSchema> & { _id: Types.ObjectId; createdAt: Date };
export const Payment = model('Payment', paymentSchema);
