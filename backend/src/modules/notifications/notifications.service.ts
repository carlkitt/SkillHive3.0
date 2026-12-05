import { Types } from 'mongoose';
import type { Deps } from '../../deps.js';
import { notFound } from '../../lib/errors.js';
import { toPage, type Page, type PageQuery } from '../../http/validate.js';
import { Notification, type NotificationDoc } from '../../models/notification.js';
import { User } from '../../models/user.js';

/**
 * The notification list (bell icon). Services call `notify` after their transaction commits;
 * it saves the notification and pushes it to every open device with the new unread count.
 */

export type NotificationData = Record<string, string | number | boolean | null | undefined>;

export interface NotifyInput {
  /** e.g. "booking.new", "mission.completed"; the app picks an icon and a screen from it. */
  type: string;
  title: string;
  body?: string;
  data?: NotificationData;
}

export interface NotificationView {
  id: string;
  type: string;
  title: string;
  body: string;
  data: NotificationData;
  read: boolean;
  createdAt: string;
}

export function toNotificationView(n: Pick<NotificationDoc, '_id' | 'type' | 'title' | 'body' | 'data' | 'readAt' | 'createdAt'>): NotificationView {
  return {
    id: String(n._id),
    type: n.type,
    title: n.title,
    body: n.body,
    data: (n.data ?? {}) as NotificationData,
    read: Boolean(n.readAt),
    createdAt: n.createdAt.toISOString(),
  };
}

const unreadCount = (userId: string | Types.ObjectId) => Notification.countDocuments({ user: userId, readAt: null });

/** Announcements reach every user: they are written and pushed this many at a time. */
const NOTIFY_CHUNK = 500;

async function unreadCounts(userIds: Types.ObjectId[]): Promise<Map<string, number>> {
  const rows = await Notification.aggregate<{ _id: Types.ObjectId; n: number }>([
    { $match: { user: { $in: userIds }, readAt: null } },
    { $group: { _id: '$user', n: { $sum: 1 } } },
  ]);
  return new Map(rows.map((r) => [String(r._id), r.n]));
}

/**
 * Saves a notification for each user and pushes it live. Never throws: a notification that
 * couldn't be saved is logged, and whatever caused it (a booking, a payment) still stands.
 * Returns how many were saved.
 */
export async function notify(
  deps: Deps,
  users: string | Types.ObjectId | (string | Types.ObjectId)[],
  input: NotifyInput,
): Promise<number> {
  const ids = [...new Set((Array.isArray(users) ? users : [users]).map(String))];
  if (ids.length === 0) return 0;
  const data = Object.fromEntries(Object.entries(input.data ?? {}).filter(([, v]) => v !== undefined));
  let saved = 0;
  for (let i = 0; i < ids.length; i += NOTIFY_CHUNK) {
    const chunk = ids.slice(i, i + NOTIFY_CHUNK).map((id) => new Types.ObjectId(id));
    try {
      const docs = await Notification.insertMany(
        chunk.map((user) => ({ user, type: input.type, title: input.title, body: input.body ?? '', data })),
      );
      saved += docs.length;
      const counts = await unreadCounts(chunk);
      for (const doc of docs) {
        const userId = String(doc.user);
        deps.realtime.toUser(userId, 'notification:new', {
          notification: toNotificationView(doc.toObject()),
          unreadCount: counts.get(userId) ?? 1,
        });
      }
    } catch (err) {
      deps.logger.warn({ err, type: input.type, users: chunk.length }, 'notification not saved');
    }
  }
  return saved;
}

/** Notifies every active admin (cash-out requests, the Sunday payout list). Never throws. */
export async function notifyAdmins(deps: Deps, input: NotifyInput): Promise<void> {
  try {
    const admins = await User.find({ roles: 'admin', status: 'active' }).select({ _id: 1 }).lean();
    await notify(deps, admins.map((a) => a._id), input);
  } catch (err) {
    deps.logger.warn({ err, type: input.type }, 'admin notification not saved');
  }
}

export async function listNotifications(userId: string, query: PageQuery): Promise<Page<NotificationView> & { unreadCount: number }> {
  const rows = await Notification.find({ user: userId })
    .sort({ _id: -1 })
    .skip((query.page - 1) * query.limit)
    .limit(query.limit + 1)
    .lean();
  const page = toPage(rows, query);
  return { ...page, items: page.items.map(toNotificationView), unreadCount: await unreadCount(userId) };
}

/** Tells the user's other devices the new count, so every bell shows the same number. */
function announceUnread(deps: Deps, userId: string, count: number): void {
  deps.realtime.toUser(userId, 'notifications:unread', { unreadCount: count });
}

export async function markNotificationRead(
  deps: Deps,
  userId: string,
  id: Types.ObjectId,
): Promise<{ notification: NotificationView; unreadCount: number }> {
  const doc =
    (await Notification.findOneAndUpdate({ _id: id, user: userId, readAt: null }, { $set: { readAt: deps.now() } }, { returnDocument: 'after' }).lean()) ??
    (await Notification.findOne({ _id: id, user: userId }).lean());
  if (!doc) throw notFound('Notification not found.');
  const count = await unreadCount(userId);
  announceUnread(deps, userId, count);
  return { notification: toNotificationView(doc), unreadCount: count };
}

export async function markAllNotificationsRead(deps: Deps, userId: string): Promise<{ unreadCount: number }> {
  await Notification.updateMany({ user: userId, readAt: null }, { $set: { readAt: deps.now() } });
  announceUnread(deps, userId, 0);
  return { unreadCount: 0 };
}
