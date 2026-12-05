import { Types } from 'mongoose';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { duplicateKeyField } from '../../db/errors.js';
import { badRequest, conflict, notFound } from '../../lib/errors.js';
import { objectIdSchema } from '../../http/validate.js';
import { Conversation, SUPPORT_UNREAD_KEY, type ConversationDoc } from '../../models/conversation.js';
import { Message, type MessageDoc } from '../../models/message.js';
import { User } from '../../models/user.js';
import { TUTOR_PUBLIC_FIELDS } from '../catalog/presenter.js';
import { track } from '../gamification/missions.service.js';
import { toPublicUser, type PublicUser } from '../users/presenter.js';

/**
 * HiveChat. Every read and write first finds the conversation with the caller among its
 * participants, so someone else's chat answers 404 (fixes v1's "read any chat"). Messages are
 * saved first, then pushed to every participant's devices.
 */

export const startConversationSchema = z
  .object({ type: z.enum(['direct', 'support']).default('direct'), userId: objectIdSchema.optional() })
  .refine((v) => v.type === 'support' || v.userId, { message: 'Pick who to message.', path: ['userId'] });

export const sendMessageSchema = z
  .object({
    /** Made by the app per message; sending again with the same one returns the saved message. */
    clientId: z.string().trim().min(1).max(64),
    body: z.string().trim().max(2000).default(''),
    sessionRequest: z
      .object({ topic: z.string().trim().min(2).max(120), preferredTime: z.string().trim().max(120).optional() })
      .optional(),
  })
  .refine((v) => v.body.length > 0 || v.sessionRequest, { message: 'Type a message.', path: ['body'] });

export const messagesQuerySchema = z.object({
  /** Messages older than this one (scrolling up); the newest when omitted. */
  before: objectIdSchema.optional(),
  limit: z.coerce.number().int().min(1).max(100).default(30),
});

export const respondSchema = z.object({ action: z.enum(['accept', 'decline']) });

export interface MessageView {
  id: string;
  conversationId: string;
  senderId: string;
  fromSupport: boolean;
  kind: string;
  body: string;
  sessionRequest?: { topic: string; preferredTime?: string; status: string; respondedAt?: string };
  clientId: string;
  /** Who has read it (besides the sender): "Seen" in a direct chat. */
  readBy: string[];
  createdAt: string;
}

export function toMessageView(m: MessageDoc): MessageView {
  const sr = m.sessionRequest;
  return {
    id: String(m._id),
    conversationId: String(m.conversation),
    senderId: String(m.sender),
    fromSupport: Boolean(m.fromSupport),
    kind: m.kind,
    body: m.body,
    sessionRequest: sr?.topic
      ? { topic: sr.topic, preferredTime: sr.preferredTime ?? undefined, status: sr.status ?? 'pending', respondedAt: sr.respondedAt?.toISOString() }
      : undefined,
    clientId: m.clientId,
    readBy: m.readBy.map(String).filter((id) => id !== String(m.sender)),
    createdAt: m.createdAt.toISOString(),
  };
}

export interface ConversationView {
  id: string;
  type: string;
  /** The other person in a direct chat; null for "Chat with SkillHive". */
  with: PublicUser | null;
  title: string;
  online: boolean;
  lastMessage: { id: string; senderId: string; kind: string; preview: string; at: string } | null;
  unread: number;
  createdAt: string;
}

const SUPPORT_TITLE = 'SkillHive Support';

/** A conversation as read: lean documents give the unread Map back as a plain object. */
type ConversationRow = Omit<ConversationDoc, 'unread'> & { unread?: unknown };

function unreadOf(c: ConversationRow, key: string): number {
  const u = c.unread;
  if (u instanceof Map) return (u.get(key) as number | undefined) ?? 0;
  return (u as Record<string, number> | undefined)?.[key] ?? 0;
}

async function toConversationViews(deps: Deps, viewerId: string, rows: ConversationRow[]): Promise<ConversationView[]> {
  const otherIds = rows.flatMap((c) => c.participants.filter((p) => String(p) !== viewerId));
  const people = new Map(
    (await User.find({ _id: { $in: otherIds } }).select(TUTOR_PUBLIC_FIELDS).lean()).map((u) => [String(u._id), u]),
  );
  return rows.map((c) => {
    const otherId = c.type === 'direct' ? c.participants.map(String).find((p) => p !== viewerId) : undefined;
    const other = otherId ? people.get(otherId) : undefined;
    const last = c.lastMessage;
    return {
      id: String(c._id),
      type: c.type,
      with: other ? toPublicUser(other) : null,
      title: c.type === 'support' ? SUPPORT_TITLE : (other?.fullName ?? 'SkillHive member'),
      online: otherId ? deps.realtime.isOnline(otherId) : false,
      lastMessage:
        last?.id && last.at
          ? { id: String(last.id), senderId: String(last.sender), kind: last.kind ?? 'text', preview: last.preview ?? '', at: last.at.toISOString() }
          : null,
      unread: unreadOf(c, viewerId),
      createdAt: c.createdAt.toISOString(),
    };
  });
}

/** The caller's chats, most recent first. */
export async function listConversations(deps: Deps, userId: string): Promise<ConversationView[]> {
  const rows = await Conversation.find({ participants: userId }).sort({ lastActivityAt: -1, _id: -1 }).limit(200).lean();
  return toConversationViews(deps, userId, rows);
}

/** A conversation the caller is part of, or 404: other people's chats don't exist for them. */
async function ownConversation(userId: string, conversationId: Types.ObjectId) {
  const c = await Conversation.findOne({ _id: conversationId, participants: userId }).lean();
  if (!c) throw notFound('Conversation not found.');
  return c;
}

/**
 * Opens the chat with someone (add a friend by ID, username or name, then message them), or the
 * caller's "Chat with SkillHive". Returns the existing conversation if there is one.
 */
export async function startConversation(
  deps: Deps,
  userId: string,
  input: z.infer<typeof startConversationSchema>,
): Promise<{ conversation: ConversationView; created: boolean }> {
  let key: string;
  let participants: Types.ObjectId[];
  if (input.type === 'support') {
    key = `support:${userId}`;
    participants = [new Types.ObjectId(userId)];
  } else {
    const otherId = String(input.userId);
    if (otherId === userId) throw badRequest('cant_message_yourself', 'You can’t start a chat with yourself.');
    const other = await User.exists({ _id: otherId, status: 'active', roles: { $in: ['learner', 'tutor'] } });
    if (!other) throw notFound('User not found.');
    const pair = [userId, otherId].sort();
    key = `direct:${pair[0]}:${pair[1]}`;
    participants = pair.map((id) => new Types.ObjectId(id));
  }

  let created = false;
  let row: ConversationRow | null = await Conversation.findOne({ key }).lean();
  if (!row) {
    try {
      const [doc] = await Conversation.create([{ type: input.type, key, participants, lastActivityAt: deps.now() }]);
      row = doc!.toObject();
      created = true;
    } catch (err) {
      if (duplicateKeyField(err) !== 'key') throw err;
      row = await Conversation.findOne({ key }).lean(); // the other person opened it at the same moment
    }
  }
  const [view] = await toConversationViews(deps, userId, [row!]);
  return { conversation: view!, created };
}

/** A page of messages, oldest first, scrolling back with `before`. */
export async function listMessages(
  userId: string,
  conversationId: Types.ObjectId,
  query: z.infer<typeof messagesQuerySchema>,
): Promise<{ items: MessageView[]; hasMore: boolean }> {
  await ownConversation(userId, conversationId);
  const rows = await Message.find({ conversation: conversationId, ...(query.before ? { _id: { $lt: query.before } } : {}) })
    .sort({ _id: -1 })
    .limit(query.limit + 1)
    .lean();
  return { items: rows.slice(0, query.limit).reverse().map(toMessageView), hasMore: rows.length > query.limit };
}

export function previewOf(m: Pick<MessageDoc, 'kind' | 'body' | 'sessionRequest'>): string {
  if (m.kind === 'session_request') return `Session request: ${m.sessionRequest?.topic ?? ''}`;
  return m.body.length > 100 ? `${m.body.slice(0, 99)}…` : m.body;
}

/** Sends to every participant's devices (the sender's other devices too). */
function pushToParticipants(deps: Deps, c: Pick<ConversationRow, 'participants'>, event: string, payload: unknown): void {
  for (const p of c.participants) deps.realtime.toUser(String(p), event, payload);
}

/**
 * Saves a message, then pushes it. A retry with the same clientId returns the saved message
 * (`created: false`) instead of sending it twice.
 */
export async function sendMessage(
  deps: Deps,
  userId: string,
  conversationId: Types.ObjectId,
  input: z.infer<typeof sendMessageSchema>,
): Promise<{ message: MessageView; created: boolean }> {
  const c = await ownConversation(userId, conversationId);
  const others = c.participants.map(String).filter((p) => p !== userId);

  const existing = await Message.findOne({ sender: userId, clientId: input.clientId }).lean();
  if (existing) {
    if (!existing.conversation.equals(c._id)) throw conflict('client_id_reused', 'That message ID was already used in another chat.');
    return { message: toMessageView(existing), created: false };
  }

  if (input.sessionRequest) {
    // Session requests go to tutors, who can answer them with a slot.
    const tutor = c.type === 'direct' && others[0] ? await User.exists({ _id: others[0], roles: 'tutor', status: 'active' }) : null;
    if (!tutor) throw conflict('not_a_tutor', 'Session requests can only be sent to a tutor.');
  }

  let message: MessageDoc;
  try {
    const [doc] = await Message.create([
      {
        conversation: c._id,
        sender: userId,
        kind: input.sessionRequest ? 'session_request' : 'text',
        body: input.body,
        sessionRequest: input.sessionRequest ? { ...input.sessionRequest, status: 'pending' } : undefined,
        clientId: input.clientId,
        readBy: [userId],
      },
    ]);
    message = doc!.toObject();
  } catch (err) {
    if (duplicateKeyField(err) !== 'sender') throw err;
    const again = await Message.findOne({ sender: userId, clientId: input.clientId }).lean();
    return { message: toMessageView(again!), created: false };
  }

  const unreadKeys = c.type === 'support' ? [SUPPORT_UNREAD_KEY] : others;
  await Conversation.updateOne(
    { _id: c._id },
    {
      $set: {
        lastMessage: { id: message._id, sender: message.sender, kind: message.kind, preview: previewOf(message), at: message.createdAt },
        lastActivityAt: message.createdAt,
      },
      $inc: Object.fromEntries(unreadKeys.map((k) => [`unread.${k}`, 1])),
    },
  );

  const view = toMessageView(message);
  pushToParticipants(deps, c, 'message:new', { conversationId: String(c._id), message: view });
  if (c.type === 'support') deps.realtime.toAdmins('support:new', { conversationId: String(c._id), message: view });
  await track(deps, userId, 'message_sent');
  return { message: view, created: true };
}

/** Marks everything in the chat as read by the caller ("Seen") and clears their unread count. */
export async function markConversationRead(deps: Deps, userId: string, conversationId: Types.ObjectId): Promise<{ unread: 0; readAt: string }> {
  const c = await ownConversation(userId, conversationId);
  const now = deps.now();
  await Conversation.updateOne({ _id: c._id }, { $set: { [`unread.${userId}`]: 0 } });
  const res = await Message.updateMany(
    { conversation: c._id, sender: { $ne: userId }, readBy: { $ne: userId } },
    { $addToSet: { readBy: new Types.ObjectId(userId) } },
  );
  if (res.modifiedCount > 0) {
    pushToParticipants(deps, c, 'message:read', { conversationId: String(c._id), userId, readAt: now.toISOString() });
  }
  return { unread: 0, readAt: now.toISOString() };
}

/** The tutor answers a session-request card: accept (they'll open a slot) or decline. */
export async function respondToSessionRequest(
  deps: Deps,
  userId: string,
  messageId: Types.ObjectId,
  input: z.infer<typeof respondSchema>,
): Promise<{ message: MessageView }> {
  const message = await Message.findOne({ _id: messageId, kind: 'session_request' }).lean();
  const c = message ? await Conversation.findOne({ _id: message.conversation, participants: userId }).lean() : null;
  if (!message || !c) throw notFound('Message not found.');
  if (String(message.sender) === userId) throw conflict('own_request', 'The tutor answers this request, not you.');

  const updated = await Message.findOneAndUpdate(
    { _id: message._id, 'sessionRequest.status': 'pending' },
    { $set: { 'sessionRequest.status': input.action === 'accept' ? 'accepted' : 'declined', 'sessionRequest.respondedAt': deps.now() } },
    { returnDocument: 'after' },
  ).lean();
  if (!updated) throw conflict('request_answered', `This request was already ${message.sessionRequest?.status ?? 'answered'}.`);
  const view = toMessageView(updated);
  pushToParticipants(deps, c, 'message:updated', { conversationId: String(c._id), message: view });
  return { message: view };
}

// ---------------------------------------------------------------------------------------------
// Socket events: typing and the online dot

/** Relays "typing…" to the other participants, if the sender is in the conversation. */
export async function relayTyping(deps: Deps, userId: string, conversationId: string, known: Set<string>): Promise<void> {
  if (!/^[a-f0-9]{24}$/i.test(conversationId)) return;
  let c = known.has(conversationId) ? await Conversation.findById(conversationId).select({ participants: 1 }).lean() : null;
  if (!c) {
    c = await Conversation.findOne({ _id: conversationId, participants: userId }).select({ participants: 1 }).lean();
    if (!c) return;
    known.add(conversationId);
  }
  for (const p of c.participants) {
    if (String(p) !== userId) deps.realtime.toUser(String(p), 'typing', { conversationId, userId });
  }
}

/** Tells everyone who has a direct chat with the user that they came online or went offline. */
export async function announcePresence(deps: Deps, userId: string, online: boolean): Promise<void> {
  try {
    const chats = await Conversation.find({ type: 'direct', participants: userId }).select({ participants: 1 }).lean();
    const others = new Set(chats.flatMap((c) => c.participants.map(String)).filter((p) => p !== userId));
    for (const other of others) deps.realtime.toUser(other, 'presence', { userId, online });
  } catch (err) {
    deps.logger.warn({ err }, 'presence not announced');
  }
}
