import { model, Schema } from 'mongoose';

/** What happened to each sign-up and which roster entry it was matched to (v1 reconciliation_log). */
const reconciliationLogSchema = new Schema(
  {
    registration: { type: Schema.Types.ObjectId, ref: 'Registration', required: true },
    roster: { type: Schema.Types.ObjectId, ref: 'RosterStudent' },
    admin: { type: Schema.Types.ObjectId, ref: 'User' },
    action: { type: String, enum: ['approved', 'rejected', 'linked', 'undone'], required: true },
    score: { type: Number },
    note: { type: String },
  },
  { collection: 'reconciliationLogs', timestamps: { createdAt: true, updatedAt: false } },
);

reconciliationLogSchema.index({ registration: 1, createdAt: -1 });

export const ReconciliationLog = model('ReconciliationLog', reconciliationLogSchema);
