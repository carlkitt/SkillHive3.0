import { Types } from 'mongoose';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { duplicateKeyField } from '../../db/errors.js';
import { conflict, notFound } from '../../lib/errors.js';
import { escapeRegex } from '../../lib/text.js';
import { pageSchema, toPage, type Page } from '../../http/validate.js';
import { Conversation, SUPPORT_UNREAD_KEY } from '../../models/conversation.js';
import { Message } from '../../models/message.js';
import { User } from '../../models/user.js';
import { notify } from '../notifications/notifications.service.js';
import { toPublicUser, type PublicUser } from '../users/presenter.js';
import { messagesQuerySchema, toMessageView, type MessageView } from './chat.service.js';

/**
 * The admin Support inbox: every "Chat with SkillHive" conversation. Any admin can read and
 * answer them; replies are marked `fromSupport`, so the student sees "SkillHive Support" and
 * never which admin wrote.
 */

export const supportListSchema = pageSchema.extend({
  unread: z.stringbool().optional(),
  /** Student name, username or ID. */
  q: z.string().trim().max(100).optional(),
});

export const supportReplySchema = z.object({
  clientId: z.string().trim().min(1).max(64),
  body: z.string().trim().min(1, 'Type a reply.').max(2000),
});

export { messagesQuerySchema as supportMessagesSchema };

export interface SupportConversationView {
  id: string;
  student: (PublicUser & { studentId?: string; online: boolean }) | null;
  lastMessage: { id: string; fromSupport: boolean; preview: string; at: string } | null;
  /** Messages from the student no admin has read yet. */
  unread: number;
  lastActivityAt: string;
}

type Row = { _id: Types.ObjectId; participants: Types.ObjectId[]; lastMessage?: unknown; unread?: unknown; lastActivityAt: Date };

function supportUnread(c: Row): number {
  const u = c.unread;
  if (u instanceof Map) return (u.get(SUPPORT_UNREAD_KEY) as number | undefined) ?? 0;
  return (u as Record<string, number> | undefined)?.[SUPPORT_UNREAD_KEY] ?? 0;
}

async function toViews(deps: Deps, rows: Row[]): Promise<SupportConversationView[]> {
  const students = new Map(
    (await User.find({ _id: { $in: rows.map((r) => r.participants[0]) } }).lean()).map((u) => [String(u._id), u]),
  );
  return rows.map((c) => {
    const student = students.get(String(c.participants[0]));
    const last = c.lastMessage as { id?: Types.ObjectId; sender?: Types.ObjectId; preview?: string; at?: Date } | undefined;
    return {
      id: String(c._id),
      student: student
        ? { ...toPublicUser(student), studentId: student.studentId ?? undefined, online: deps.realtime.isOnline(String(student._id)) }
        : null,
      lastMessage:
        last?.id && last.at
          ? { id: String(last.id), fromSupport: !c.participants.some((p) => last.sender?.equals(p)), preview: last.preview ?? '', at: last.at.toISOString() }
          : null,
      unread: supportUnread(c),
      lastActivityAt: c.lastActivityAt.toISOString(),
    };
  });
}

/** Unanswered chats first when `unread` is set; otherwise the most recent first. */
export async function listSupportConversations(
  deps: Deps,
  query: z.infer<typeof supportListSchema>,
): Promise<Page<SupportConversationView> & { unreadConversations: number }> {
  const filter: Record<string, unknown> = { type: 'support' };
  if (query.unread) filter[`unread.${SUPPORT_UNREAD_KEY}`] = { $gt: 0 };
  if (query.q) {
    const text = { $regex: escapeRegex(query.q), $options: 'i' };
    const users = await User.find({ $or: [{ fullName: text }, { username: text }, { studentId: query.q.toUpperCase() }] })
      .select({ _id: 1 })
      .limit(200)
      .lean();
    filter['participants'] = { $in: users.map((u) => u._id) };
  }
  const [rows, unreadConversations] = await Promise.all([
    Conversation.find(filter)
      .sort({ lastActivityAt: -1, _id: -1 })
      .skip((query.page - 1) * query.limit)
      .limit(query.limit + 1)
      .lean(),
    Conversation.countDocuments({ type: 'support', [`unread.${SUPPORT_UNREAD_KEY}`]: { $gt: 0 } }),
  ]);
  const page = toPage(rows as Row[], query);
  return { ...page, items: await toViews(deps, page.items), unreadConversations };
}

async function supportConversation(id: Types.ObjectId) {
  const c = await Conversation.findOne({ _id: id, type: 'support' }).lean();
  if (!c) throw notFound('Support conversation not found.');
  return c;
}

export async function getSupportConversation(deps: Deps, id: Types.ObjectId): Promise<SupportConversationView> {
  return (await toViews(deps, [(await supportConversation(id))]))[0]!;
}

export async function listSupportMessages(
  id: Types.ObjectId,
  query: z.infer<typeof messagesQuerySchema>,
): Promise<{ items: MessageView[]; hasMore: boolean }> {
  await supportConversation(id);
  const rows = await Message.find({ conversation: id, ...(query.before ? { _id: { $lt: query.before } } : {}) })
    .sort({ _id: -1 })
    .limit(query.limit + 1)
    .lean();
  return { items: rows.slice(0, query.limit).reverse().map(toMessageView), hasMore: rows.length > query.limit };
}

/**
 * An admin answers. Saved first, then pushed to the student's devices and to the other admins'
 * inboxes; the student also gets a notification, since answers can come hours later. A retry
 * with the same clientId returns the saved reply.
 */
export async function replySupport(
  deps: Deps,
  adminId: string,
  id: Types.ObjectId,
  input: z.infer<typeof supportReplySchema>,
): Promise<{ message: MessageView; created: boolean }> {
  const c = await supportConversation(id);
  const studentId = String(c.participants[0]);

  const existing = await Message.findOne({ sender: adminId, clientId: input.clientId }).lean();
  if (existing) {
    if (!existing.conversation.equals(c._id)) throw conflict('client_id_reused', 'That message ID was already used in another chat.');
    return { message: toMessageView(existing), created: false };
  }
  let message;
  try {
    const [doc] = await Message.create([
      { conversation: c._id, sender: adminId, fromSupport: true, kind: 'text', body: input.body, clientId: input.clientId, readBy: [adminId] },
    ]);
    message = doc!.toObject();
  } catch (err) {
    if (duplicateKeyField(err) !== 'sender') throw err;
    return { message: toMessageView((await Message.findOne({ sender: adminId, clientId: input.clientId }).lean())!), created: false };
  }

  const preview = message.body.length > 100 ? `${message.body.slice(0, 99)}…` : message.body;
  await Conversation.updateOne(
    { _id: c._id },
    {
      $set: {
        lastMessage: { id: message._id, sender: message.sender, kind: message.kind, preview, at: message.createdAt },
        lastActivityAt: message.createdAt,
        // Answering means the admins have seen the chat.
        [`unread.${SUPPORT_UNREAD_KEY}`]: 0,
      },
      $inc: { [`unread.${studentId}`]: 1 },
    },
  );
  const view = toMessageView(message);
  deps.realtime.toUser(studentId, 'message:new', { conversationId: String(c._id), message: view });
  deps.realtime.toAdmins('support:updated', { conversationId: String(c._id), message: view });
  await notify(deps, studentId, {
    type: 'support.reply',
    title: 'SkillHive Support replied',
    body: preview,
    data: { conversationId: String(c._id) },
  });
  return { message: view, created: true };
}

/** An admin opened the chat: the inbox count clears for every admin, and the student sees "Seen". */
export async function markSupportRead(deps: Deps, adminId: string, id: Types.ObjectId): Promise<{ unread: 0; readAt: string }> {
  const c = await supportConversation(id);
  const now = deps.now();
  await Conversation.updateOne({ _id: c._id }, { $set: { [`unread.${SUPPORT_UNREAD_KEY}`]: 0 } });
  const res = await Message.updateMany(
    { conversation: c._id, fromSupport: { $ne: true }, readBy: { $ne: new Types.ObjectId(adminId) } },
    { $addToSet: { readBy: new Types.ObjectId(adminId) } },
  );
  if (res.modifiedCount > 0) {
    deps.realtime.toUser(String(c.participants[0]), 'message:read', { conversationId: String(c._id), userId: 'support', readAt: now.toISOString() });
  }
  deps.realtime.toAdmins('support:read', { conversationId: String(c._id) });
  return { unread: 0, readAt: now.toISOString() };
}
