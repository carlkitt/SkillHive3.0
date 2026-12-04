import { model, Schema, type InferSchemaType, type Types } from 'mongoose';
import { wholeNumber } from './common.js';

export const CASHOUT_STATUSES = ['requested', 'paid', 'rejected'] as const;
export type CashoutStatus = (typeof CASHOUT_STATUSES)[number];

/**
 * A tutor's request to turn earned Honey into pesos on GCash. The Honey is held from the moment
 * of the request; an admin sends the money on the payout date (a Sunday, Asia/Manila) and marks
 * it paid, or rejects it and the Honey goes back.
 */
const cashoutSchema = new Schema(
  {
    tutor: { type: Schema.Types.ObjectId, ref: 'User', required: true },
    honey: { ...wholeNumber(0), min: 1 },
    pesoCentavos: { ...wholeNumber(0), min: 1 },
    // The account at the time of the request: a later change doesn't redirect this payout.
    gcash: {
      number: { type: String, required: true },
      name: { type: String, required: true },
    },
    /** The Sunday it's paid, as a Manila calendar date "YYYY-MM-DD". */
    payoutDate: { type: String, required: true, match: /^\d{4}-\d{2}-\d{2}$/ },
    status: { type: String, enum: CASHOUT_STATUSES, default: 'requested' },

    gcashReference: { type: String, trim: true, maxlength: 60 },
    receiptPath: { type: String },
    paidAt: { type: Date },
    paidBy: { type: Schema.Types.ObjectId, ref: 'User' },

    rejectReason: { type: String, trim: true, maxlength: 300 },
    rejectedAt: { type: Date },
    rejectedBy: { type: Schema.Types.ObjectId, ref: 'User' },
  },
  { collection: 'cashouts', timestamps: true },
);

cashoutSchema.index({ status: 1, payoutDate: 1 });
cashoutSchema.index({ tutor: 1, createdAt: -1 });

export type CashoutDoc = InferSchemaType<typeof cashoutSchema> & { _id: Types.ObjectId; createdAt: Date };
export const Cashout = model('Cashout', cashoutSchema);
