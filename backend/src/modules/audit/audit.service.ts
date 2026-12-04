import type { ClientSession, Types } from 'mongoose';
import { AuditLog } from '../../models/audit-log.js';

export interface AuditEntry {
  actor?: Types.ObjectId | string | undefined;
  actorRoles?: string[];
  /** Dotted verb, e.g. "registration.approved", "auth.password_changed". */
  action: string;
  target?: { kind: string; id: Types.ObjectId | string };
  details?: Record<string, unknown>;
  ip?: string | undefined;
  userAgent?: string | undefined;
}

/** Appends one audit line; pass `session` to keep it in the same transaction as the change. */
export async function recordAudit(entry: AuditEntry, session?: ClientSession): Promise<void> {
  await AuditLog.create([entry], session ? { session } : {});
}
