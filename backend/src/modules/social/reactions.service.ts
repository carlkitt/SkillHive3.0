import { Types } from 'mongoose';
import { z } from 'zod';
import { withTransaction } from '../../db/connect.js';
import { duplicateKeyField } from '../../db/errors.js';
import { AppError, notFound } from '../../lib/errors.js';
import { pageSchema, toPage, type Page } from '../../http/validate.js';
import { Reaction, REACTION_KINDS, type ReactionKind } from '../../models/reaction.js';
import { TutoringSession } from '../../models/tutoring-session.js';
import { User } from '../../models/user.js';
import { visibleSessionTutor } from '../catalog/catalog.service.js';
import { TUTOR_PUBLIC_FIELDS, toReactionSummary, type ReactionSummary } from '../catalog/presenter.js';
import { toPublicUser, type PublicUser } from '../users/presenter.js';

/**
 * Reactions to a session post (FEED_PLAN F3): one per person, which they can change or remove.
 * The session's counts change in the same transaction as the reaction, reading the old kind
 * from the reaction itself, so switching back and forth many times at once leaves them exact.
 */

export const reactionSchema = z.object({ kind: z.enum(REACTION_KINDS) }).strict();
export const whoReactedSchema = pageSchema.extend({ kind: z.enum(REACTION_KINDS).optional() });

/** A session the user may react to: one learners can see, and not their own. */
async function reactableSession(userId: string, sessionId: Types.ObjectId): Promise<void> {
  const tutor = await visibleSessionTutor(sessionId);
  if (!tutor) throw notFound('Session not found.');
  if (String(tutor) === userId) throw new AppError(403, 'own_session', 'You can’t react to your own session.');
}

async function summaryOf(sessionId: Types.ObjectId, mine: ReactionKind | null): Promise<ReactionSummary> {
  const session = await TutoringSession.findById(sessionId).select({ reactions: 1 }).lean();
  return toReactionSummary(session?.reactions, mine);
}

/** Retried once when two first reactions from the same person race to create the row. */
async function onceMoreOnDuplicate<T>(fn: () => Promise<T>): Promise<T> {
  try {
    return await fn();
  } catch (err) {
    if (duplicateKeyField(err) !== 'session') throw err;
    return fn();
  }
}

export async function setReaction(userId: string, sessionId: Types.ObjectId, kind: ReactionKind): Promise<ReactionSummary> {
  await reactableSession(userId, sessionId);
  const user = new Types.ObjectId(userId);
  await onceMoreOnDuplicate(() =>
    withTransaction(async (session) => {
      const previous = await Reaction.findOneAndUpdate(
        { session: sessionId, user },
        { $set: { kind } },
        { upsert: true, returnDocument: 'before', session },
      ).lean();
      if (previous?.kind === kind) return;
      const inc: Record<string, number> = { [`reactions.${kind}`]: 1 };
      if (previous) inc[`reactions.${previous.kind}`] = -1;
      else inc['reactionTotal'] = 1;
      await TutoringSession.updateOne({ _id: sessionId }, { $inc: inc }, { session });
    }),
  );
  return summaryOf(sessionId, kind);
}

export async function removeReaction(userId: string, sessionId: Types.ObjectId): Promise<ReactionSummary> {
  // No visibility check: taking a reaction back is always allowed, even from a hidden session.
  await withTransaction(async (session) => {
    const removed = await Reaction.findOneAndDelete({ session: sessionId, user: userId }, { session }).lean();
    if (!removed) return;
    await TutoringSession.updateOne(
      { _id: sessionId },
      { $inc: { [`reactions.${removed.kind}`]: -1, reactionTotal: -1 } },
      { session },
    );
  });
  return summaryOf(sessionId, null);
}

export interface ReactorEntry {
  user: PublicUser;
  kind: ReactionKind;
}

/** Who reacted, newest first, all kinds or one (signed-in users only: FEED_PLAN F4). */
export async function listReactions(
  userId: string,
  sessionId: Types.ObjectId,
  query: z.infer<typeof whoReactedSchema>,
): Promise<Page<ReactorEntry> & { reactions: ReactionSummary }> {
  if (!(await visibleSessionTutor(sessionId))) throw notFound('Session not found.');
  const rows = await Reaction.find({ session: sessionId, ...(query.kind ? { kind: query.kind } : {}) })
    .sort({ updatedAt: -1, _id: -1 })
    .skip((query.page - 1) * query.limit)
    .limit(query.limit + 1)
    .lean();
  const page = toPage(rows, query);
  const users = new Map(
    (await User.find({ _id: { $in: page.items.map((r) => r.user) }, status: 'active' }).select(TUTOR_PUBLIC_FIELDS).lean()).map((u) => [
      String(u._id),
      u,
    ]),
  );
  const mine = (await Reaction.findOne({ session: sessionId, user: userId }).select({ kind: 1 }).lean())?.kind ?? null;
  return {
    ...page,
    items: page.items.flatMap((r) => {
      const u = users.get(String(r.user));
      return u ? [{ user: toPublicUser(u), kind: r.kind }] : [];
    }),
    reactions: await summaryOf(sessionId, mine),
  };
}

/** The user's own reactions to these sessions (for cards and pages). */
export async function myReactions(userId: string, sessionIds: Types.ObjectId[]): Promise<Map<string, ReactionKind>> {
  if (sessionIds.length === 0) return new Map();
  const rows = await Reaction.find({ user: userId, session: { $in: sessionIds } }).select({ session: 1, kind: 1 }).lean();
  return new Map(rows.map((r) => [String(r.session), r.kind]));
}
