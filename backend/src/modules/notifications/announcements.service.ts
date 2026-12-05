import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { escapeRegex } from '../../lib/text.js';
import { pageSchema, toPage, type Page } from '../../http/validate.js';
import { Announcement, ANNOUNCEMENT_AUDIENCES, type AnnouncementDoc } from '../../models/announcement.js';
import { User } from '../../models/user.js';
import type { AdminContext } from '../admin/context.js';
import { recordAudit } from '../audit/audit.service.js';
import { notify } from './notifications.service.js';

/** Announcements: one message to every learner, every tutor, or both (optionally one college). */

export const announcementSchema = z.object({
  title: z.string().trim().min(3).max(120),
  body: z.string().trim().min(3).max(500),
  audience: z.enum(ANNOUNCEMENT_AUDIENCES).default('all'),
  college: z.preprocess((v) => (v === '' ? undefined : v), z.string().trim().min(2).max(80).optional()),
});
export const announcementListSchema = pageSchema;

export interface AnnouncementView {
  id: string;
  title: string;
  body: string;
  audience: string;
  college?: string;
  sentBy: string;
  recipientCount: number;
  createdAt: string;
}

function toView(a: AnnouncementDoc): AnnouncementView {
  return {
    id: String(a._id),
    title: a.title,
    body: a.body,
    audience: a.audience,
    college: a.college ?? undefined,
    sentBy: String(a.sentBy),
    recipientCount: a.recipientCount,
    createdAt: a.createdAt.toISOString(),
  };
}

/** Active students and tutors the announcement is for. Staff-only accounts never get one. */
function recipientFilter(input: z.infer<typeof announcementSchema>): Record<string, unknown> {
  const roles =
    input.audience === 'tutors'
      ? { roles: 'tutor' }
      : input.audience === 'learners'
        ? { roles: { $in: ['learner'], $nin: ['tutor'] } }
        : { roles: { $in: ['learner', 'tutor'] } };
  return {
    status: 'active',
    ...roles,
    ...(input.college ? { college: { $regex: `^${escapeRegex(input.college)}$`, $options: 'i' } } : {}),
  };
}

/** How many people an announcement would reach, before sending it. */
export async function countRecipients(input: z.infer<typeof announcementSchema>): Promise<number> {
  return User.countDocuments(recipientFilter(input));
}

export async function sendAnnouncement(deps: Deps, input: z.infer<typeof announcementSchema>, ctx: AdminContext): Promise<AnnouncementView> {
  const recipients = (await User.find(recipientFilter(input)).select({ _id: 1 }).lean()).map((u) => u._id);
  const [announcement] = await Announcement.create([{ ...input, sentBy: ctx.adminId, recipientCount: 0 }]);
  const delivered = await notify(deps, recipients, {
    type: 'announcement',
    title: input.title,
    body: input.body,
    data: { announcementId: String(announcement!._id) },
  });
  announcement!.recipientCount = delivered;
  await announcement!.save();
  await recordAudit({
    actor: ctx.adminId,
    actorRoles: ['admin'],
    action: 'announcement.sent',
    target: { kind: 'announcement', id: announcement!._id },
    details: { audience: input.audience, college: input.college, recipients: delivered },
    ...ctx.meta,
  });
  return toView(announcement!.toObject());
}

export async function listAnnouncements(query: z.infer<typeof announcementListSchema>): Promise<Page<AnnouncementView>> {
  const rows = await Announcement.find()
    .sort({ createdAt: -1, _id: -1 })
    .skip((query.page - 1) * query.limit)
    .limit(query.limit + 1)
    .lean();
  return toPage(rows.map(toView), query);
}
