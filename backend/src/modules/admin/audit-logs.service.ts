import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { escapeRegex } from '../../lib/text.js';
import { objectIdSchema, pageSchema, toPage, type Page } from '../../http/validate.js';
import { AuditLog } from '../../models/audit-log.js';
import { User } from '../../models/user.js';
import { dateRangeSchema, resolveRange } from './range.js';

/** The audit trail: every admin action and security event, newest first. */

export const auditListSchema = pageSchema.extend(dateRangeSchema.shape).extend({
  /** An exact action ("cashout.paid") or a prefix ending in a dot ("registration."). */
  action: z.string().trim().max(60).optional(),
  actorId: objectIdSchema.optional(),
  targetId: objectIdSchema.optional(),
});

export interface AuditLogView {
  id: string;
  action: string;
  actor: { id: string; username: string; fullName: string } | null;
  target?: { kind?: string; id?: string };
  details?: unknown;
  ip?: string;
  userAgent?: string;
  createdAt: string;
}

export async function listAuditLogs(deps: Deps, query: z.infer<typeof auditListSchema>): Promise<Page<AuditLogView>> {
  const filter: Record<string, unknown> = {};
  if (query.from || query.to) {
    const range = resolveRange(deps, query);
    filter['createdAt'] = { $gte: range.start, $lt: range.end };
  }
  if (query.action) filter['action'] = query.action.endsWith('.') ? { $regex: `^${escapeRegex(query.action)}` } : query.action;
  if (query.actorId) filter['actor'] = query.actorId;
  if (query.targetId) filter['target.id'] = query.targetId;
  const rows = await AuditLog.find(filter)
    .sort({ createdAt: -1, _id: -1 })
    .skip((query.page - 1) * query.limit)
    .limit(query.limit + 1)
    .lean();
  const actors = new Map(
    (await User.find({ _id: { $in: rows.map((r) => r.actor).filter(Boolean) } }).select({ username: 1, fullName: 1 }).lean()).map((u) => [
      String(u._id),
      { id: String(u._id), username: u.username, fullName: u.fullName },
    ]),
  );
  return toPage(
    rows.map((r) => ({
      id: String(r._id),
      action: r.action,
      actor: r.actor ? (actors.get(String(r.actor)) ?? { id: String(r.actor), username: '', fullName: 'Deleted account' }) : null,
      target: r.target?.kind || r.target?.id ? { kind: r.target.kind ?? undefined, id: r.target.id ? String(r.target.id) : undefined } : undefined,
      details: (r.details as unknown) ?? undefined,
      ip: r.ip ?? undefined,
      userAgent: r.userAgent ?? undefined,
      createdAt: (r as unknown as { createdAt: Date }).createdAt.toISOString(),
    })),
    query,
  );
}
