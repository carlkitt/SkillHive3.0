import { Types } from 'mongoose';
import { z } from 'zod';
import { badRequest, notFound } from '../../lib/errors.js';
import { normalizeSearchText } from '../../lib/text.js';
import type { Deps } from '../../deps.js';
import { objectIdSchema } from '../../http/validate.js';
import { Category } from '../../models/category.js';
import { TutoringSession, type TutoringSessionDoc } from '../../models/tutoring-session.js';
import { User } from '../../models/user.js';
import {
  toReactionSummary,
  toSessionImageView,
  toSlotView,
  type ReactionSummary,
  type SessionImageView,
  type SlotView,
} from '../catalog/presenter.js';
import { RULES, skillsSchema } from './rules.js';

export const createSessionSchema = z.object({
  categoryId: objectIdSchema,
  title: z.string().trim().min(5, 'Use at least 5 characters.').max(80),
  description: z.string().trim().min(20, 'Describe the session in at least 20 characters.').max(2000),
  skills: skillsSchema,
  /**
   * Older apps price the whole session here. Today each topic (slot) has its own price and the
   * session's becomes the lowest of them; a topic opened without one costs this.
   */
  priceHoney: z
    .number('Enter the price in Honey.')
    .int('Honey prices are whole numbers.')
    .min(1)
    .max(RULES.maxPriceHoney)
    .optional(),
});

export const updateSessionSchema = createSessionSchema.partial().extend({ active: z.boolean().optional() }).strict();

export interface OwnSessionView {
  id: string;
  title: string;
  description: string;
  skills: string[];
  /** The lowest price among its open topics; 0 before its first topic opens. */
  priceHoney: number;
  categoryId: string;
  active: boolean;
  ratingAvg?: number;
  ratingCount: number;
  completedCount: number;
  upcomingSlotCount: number;
  nextSlot: SlotView | null;
  createdAt: string;
  /** In display order; the first is the cover. */
  images: SessionImageView[];
  reactions: ReactionSummary;
  /** When it last showed at the top of the feed; absent until its first times open. */
  postedAt?: string;
}

type SessionFields = Pick<
  TutoringSessionDoc,
  | '_id'
  | 'title'
  | 'description'
  | 'skills'
  | 'priceHoney'
  | 'category'
  | 'active'
  | 'ratingAvg'
  | 'ratingCount'
  | 'completedCount'
  | 'createdAt'
  | 'images'
  | 'reactions'
  | 'postedAt'
>;

/** What search matches against: title, skills, description and the tutor's name, normalised. */
export function buildSearchText(session: Pick<TutoringSessionDoc, 'title' | 'skills' | 'description'>, tutorName: string): string {
  return normalizeSearchText([session.title, session.skills.join(' '), session.description ?? '', tutorName].join(' '));
}

async function assertActiveCategory(categoryId: Types.ObjectId): Promise<void> {
  if (!(await Category.exists({ _id: categoryId, active: true }))) {
    throw badRequest('invalid_category', 'Pick one of the categories in the list.');
  }
}

async function tutorName(tutorId: Types.ObjectId | string): Promise<string> {
  const tutor = await User.findById(tutorId).select({ fullName: 1 }).lean();
  return tutor?.fullName ?? '';
}

export async function createSession(
  _deps: Deps,
  tutorId: string,
  input: z.infer<typeof createSessionSchema>,
): Promise<OwnSessionView> {
  await assertActiveCategory(input.categoryId);
  const { categoryId, ...fields } = input;
  const [created] = await TutoringSession.create([
    { ...fields, tutor: tutorId, category: categoryId, searchText: buildSearchText(fields, await tutorName(tutorId)) },
  ]);
  return toOwnSessionView(created!.toObject(), []);
}

export async function updateSession(
  deps: Deps,
  tutorId: string,
  sessionId: Types.ObjectId,
  input: z.infer<typeof updateSessionSchema>,
): Promise<OwnSessionView> {
  const session = await TutoringSession.findOne({ _id: sessionId, tutor: tutorId });
  if (!session) throw notFound('Session not found.');
  const { categoryId, ...fields } = input;
  if (categoryId) {
    await assertActiveCategory(categoryId);
    session.category = categoryId;
  }
  session.set(fields);
  if (fields.title !== undefined || fields.skills !== undefined || fields.description !== undefined) {
    session.searchText = buildSearchText(session, await tutorName(tutorId));
  }
  await session.save();
  const [view] = await listOwnSessions(deps, tutorId, session._id);
  return view!;
}

/**
 * The tutor's own sessions, active and inactive, newest first, each with its upcoming slots
 * (any that are scheduled and not over, full or not).
 */
export async function listOwnSessions(deps: Deps, tutorId: string, onlyId?: Types.ObjectId): Promise<OwnSessionView[]> {
  const now = deps.now();
  const rows = await TutoringSession.aggregate<SessionFields & { upcoming: Parameters<typeof toSlotView>[0][] }>([
    { $match: { tutor: new Types.ObjectId(tutorId), ...(onlyId ? { _id: onlyId } : {}) } },
    { $sort: { createdAt: -1 } },
    {
      $lookup: {
        from: 'slots',
        localField: '_id',
        foreignField: 'session',
        as: 'upcoming',
        pipeline: [{ $match: { status: { $in: ['scheduled', 'live'] }, endsAt: { $gt: now } } }, { $sort: { startsAt: 1 } }],
      },
    },
    { $project: { searchText: 0 } },
  ]);
  return rows.map((r) => toOwnSessionView(r, r.upcoming));
}

function toOwnSessionView(s: SessionFields, upcoming: Parameters<typeof toSlotView>[0][]): OwnSessionView {
  return {
    id: String(s._id),
    title: s.title,
    description: s.description ?? '',
    skills: s.skills,
    priceHoney: s.priceHoney ?? 0,
    categoryId: String(s.category),
    active: s.active,
    ratingAvg: s.ratingAvg ?? undefined,
    ratingCount: s.ratingCount,
    completedCount: s.completedCount,
    upcomingSlotCount: upcoming.length,
    nextSlot: upcoming[0] ? toSlotView(upcoming[0], s.priceHoney) : null,
    createdAt: s.createdAt.toISOString(),
    images: (s.images ?? []).map(toSessionImageView),
    reactions: toReactionSummary(s.reactions),
    postedAt: s.postedAt?.toISOString(),
  };
}

/** Recomputes search text for all of a tutor's sessions (after an admin changes the tutor's name). */
export async function refreshTutorSearchText(tutorId: Types.ObjectId | string): Promise<void> {
  const name = await tutorName(tutorId);
  const sessions = await TutoringSession.find({ tutor: tutorId }).select({ title: 1, skills: 1, description: 1 });
  for (const s of sessions) {
    await TutoringSession.updateOne({ _id: s._id }, { $set: { searchText: buildSearchText(s, name) } });
  }
}
