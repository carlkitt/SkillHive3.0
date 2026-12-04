import { model, Schema, type InferSchemaType, type Types } from 'mongoose';

export const HONEY_TX_TYPES = [
  'topup', // GCash top-up (Phase 3)
  'cashout_hold', // cash-out requested: earned Honey moves to "held"
  'cashout_paid', // admin sent the GCash payout: held Honey leaves
  'cashout_returned', // cash-out rejected: held Honey comes back, still cashable
  'admin_adjust', // correction by an admin, with a reason
  'opening_balance', // balance brought over from v1 (Phase 8)
  'booking_payment', // learner pays for a seat; held in escrow (Phase 4)
  'booking_refund', // escrow back to the learner (Phase 4)
  'earning', // escrow released to the tutor (Phase 4)
] as const;
export type HoneyTxType = (typeof HONEY_TX_TYPES)[number];

const signedWhole = (required = true) => ({
  type: Number,
  required,
  default: required ? undefined : 0,
  validate: { validator: Number.isInteger, message: '{PATH} must be a whole number' },
});

/**
 * The Honey ledger: one line per wallet change, written in the same transaction as the change
 * (BUILD_PLAN §7 rule 2). Each line says how the three parts of the wallet moved and where they
 * ended up, so the ledger audit can rebuild every wallet from its lines.
 */
const honeyTransactionSchema = new Schema(
  {
    user: { type: Schema.Types.ObjectId, ref: 'User', required: true },
    type: { type: String, enum: HONEY_TX_TYPES, required: true },
    /** Change to the spendable balance (+ in, − out). */
    amount: signedWhole(),
    /** Change to the earned, cash-out-able part of the balance. */
    cashableDelta: signedWhole(false),
    /** Change to Honey held for a pending cash-out. */
    heldDelta: signedWhole(false),
    balanceAfter: signedWhole(),
    cashableAfter: signedWhole(),
    heldAfter: signedWhole(),
    ref: {
      kind: { type: String },
      id: { type: Schema.Types.ObjectId },
    },
    /** Unique per real-world event ("topup:TU-…", "cashout:<id>:paid"), so nothing applies twice. */
    idempotencyKey: { type: String, required: true },
    note: { type: String, trim: true, maxlength: 300 },
    admin: { type: Schema.Types.ObjectId, ref: 'User' },
  },
  { collection: 'honeyTransactions', timestamps: { createdAt: true, updatedAt: false } },
);

honeyTransactionSchema.index({ idempotencyKey: 1 }, { unique: true });
honeyTransactionSchema.index({ user: 1, createdAt: -1, _id: -1 });

export type HoneyTransactionDoc = InferSchemaType<typeof honeyTransactionSchema> & { _id: Types.ObjectId; createdAt: Date };
export const HoneyTransaction = model('HoneyTransaction', honeyTransactionSchema);
