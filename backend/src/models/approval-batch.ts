import { model, Schema } from 'mongoose';

/** A bulk approval of strong matches, recorded so the last batch can be undone (v1 approval_shadow). */
const approvalBatchSchema = new Schema(
  {
    admin: { type: Schema.Types.ObjectId, ref: 'User', required: true },
    registrations: [{ type: Schema.Types.ObjectId, ref: 'Registration' }],
    usersCreated: [{ type: Schema.Types.ObjectId, ref: 'User' }],
    undoneAt: { type: Date },
    undoneBy: { type: Schema.Types.ObjectId, ref: 'User' },
  },
  { collection: 'approvalBatches', timestamps: true },
);

export const ApprovalBatch = model('ApprovalBatch', approvalBatchSchema);
