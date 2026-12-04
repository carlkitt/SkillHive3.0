import { model, Schema, type InferSchemaType } from 'mongoose';

/** Every admin action and every security event, append-only (v1 admin_logs). */
const auditLogSchema = new Schema(
  {
    actor: { type: Schema.Types.ObjectId, ref: 'User' },
    actorRoles: { type: [String], default: [] },
    action: { type: String, required: true },
    target: {
      kind: { type: String },
      id: { type: Schema.Types.ObjectId },
    },
    details: { type: Schema.Types.Mixed },
    ip: { type: String },
    userAgent: { type: String },
  },
  { collection: 'auditLogs', timestamps: { createdAt: true, updatedAt: false } },
);

auditLogSchema.index({ createdAt: -1 });
auditLogSchema.index({ 'target.id': 1, createdAt: -1 });
auditLogSchema.index({ actor: 1, createdAt: -1 });

export type AuditLogDoc = InferSchemaType<typeof auditLogSchema>;
export const AuditLog = model('AuditLog', auditLogSchema);
