import type { PipelineStage, Types } from 'mongoose';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { notFound } from '../../lib/errors.js';
import { escapeRegex, normalizeSearchText, searchTokens } from '../../lib/text.js';
import { Category } from '../../models/category.js';
import { FeaturedTutor } from '../../models/featured-tutor.js';
import { Slot } from '../../models/slot.js';
import { TutoringSession } from '../../models/tutoring-session.js';
import { User } from '../../models/user.js';
import { objectIdSchema, pageSchema, toPage, type Page } from '../../http/validate.js';
import { followedAmong } from '../social/follows.service.js';
import { myReactions } from '../social/reactions.service.js';
import { toPublicUser, type PublicUser } from '../users/presenter.js';
import {
  TUTOR_PUBLIC_FIELDS,
  toCategoryView,
  toSessionCard,
  toSessionDetail,
  toSlotView,
  toTutorCard,
  type CategoryView,
  type SessionCard,
  type SessionDetail,
  type SessionRow,
  type SlotView,
  type TutorCard,
  type TutorRow,
} from './presenter.js';

/**
 * What learners and guests browse. A session is visible only while it is active, its category is
 * active and its tutor is an active tutor, so deactivating any of the three hides it everywhere.
 */

const FAR_FUTURE = new Date(8.64e15);

/** Joins the tutor (public fields, must be an active tutor) and the category (must be active). */
export const visibleStages: PipelineStage[] = [
  {
    $lookup: {
      from: 'users',
      localField: 'tutor',
      foreignField: '_id',
      as: 'tutorDoc',
      pipeline: [{ $match: { status: 'active', roles: 'tutor' } }, { $project: TUTOR_PUBLIC_FIELDS }],
    },
  },
  { $unwind: '$tutorDoc' },
  {
    $lookup: {
      from: 'categories',
      localField: 'category',
      foreignField: '_id',
      as: 'categoryDoc',
      pipeline: [{ $match: { active: true } }, { $project: { slug: 1, name: 1, description: 1, icon: 1, color: 1 } }],
    },
  },
  { $unwind: '$categoryDoc' },
];

/** Adds `nextSlot`: the soonest scheduled slot that hasn't started and still has a seat. */
function nextSlotStages(now: Date): PipelineStage[] {
  return [
    {
      $lookup: {
        from: 'slots',
        localField: '_id',
        foreignField: 'session',
        as: 'nextSlots',
        pipeline: [
          { $match: { status: 'scheduled', startsAt: { $gt: now }, $expr: { $lt: ['$bookedCount', '$capacity'] } } },
          { $sort: { startsAt: 1 } },
          { $limit: 1 },
        ],
      },
    },
    { $addFields: { nextSlot: { $first: '$nextSlots' } } },
    { $project: { nextSlots: 0, searchText: 0 } },
  ];
}

export const SESSION_SORTS = ['recommended', 'soonest', 'rating', 'price_low', 'price_high', 'newest'] as const;
export type SessionSort = (typeof SESSION_SORTS)[number];

function sortStages(sort: SessionSort): PipelineStage[] {
  switch (sort) {
    case 'soonest':
      return [
        { $addFields: { _nextStart: { $ifNull: ['$nextSlot.startsAt', FAR_FUTURE] } } },
        { $sort: { _nextStart: 1, _id: 1 } },
      ];
    case 'rating':
      return [
        { $addFields: { _rating: { $ifNull: ['$ratingAvg', -1] } } },
        { $sort: { _rating: -1, ratingCount: -1, _id: 1 } },
      ];
    case 'price_low':
      return [{ $sort: { priceHoney: 1, _id: 1 } }];
    case 'price_high':
      return [{ $sort: { priceHoney: -1, _id: 1 } }];
    case 'newest':
      return [{ $sort: { createdAt: -1, _id: 1 } }];
    case 'recommended':
      // Bookable first, then the best rated and most taught.
      return [
        {
          $addFields: {
            _bookable: { $cond: [{ $ifNull: ['$nextSlot', false] }, 1, 0] },
            _rating: { $ifNull: ['$ratingAvg', 0] },
          },
        },
        { $sort: { _bookable: -1, _rating: -1, completedCount: -1, createdAt: -1, _id: 1 } },
      ];
  }
}

async function sessionRows(match: Record<string, unknown>, now: Date, tail: PipelineStage[]): Promise<SessionRow[]> {
  return TutoringSession.aggregate<SessionRow>([
    { $match: { active: true, ...match } },
    ...visibleStages,
    ...nextSlotStages(now),
    ...tail,
  ]);
}

/** The tutor of a session learners can see (active, with an active tutor and category), or null. */
export async function visibleSessionTutor(sessionId: Types.ObjectId): Promise<Types.ObjectId | null> {
  const [row] = await TutoringSession.aggregate<{ tutor: Types.ObjectId }>([
    { $match: { _id: sessionId, active: true } },
    ...visibleStages,
    { $project: { tutor: 1 } },
  ]);
  return row?.tutor ?? null;
}

// ---------------------------------------------------------------- categories

export async function listCategories(): Promise<(CategoryView & { sessionCount: number })[]> {
  const [categories, counts] = await Promise.all([
    Category.find({ active: true }).sort({ sortOrder: 1, name: 1 }).lean(),
    TutoringSession.aggregate<{ _id: Types.ObjectId; count: number }>([
      { $match: { active: true } },
      ...visibleStages,
      { $group: { _id: '$category', count: { $sum: 1 } } },
    ]),
  ]);
  const byCategory = new Map(counts.map((c) => [String(c._id), c.count]));
  return categories.map((c) => ({ ...toCategoryView(c), sessionCount: byCategory.get(String(c._id)) ?? 0 }));
}

export const categorySessionsSchema = pageSchema.extend({ sort: z.enum(SESSION_SORTS).default('recommended') });

export async function listCategorySessions(
  deps: Deps,
  categoryId: Types.ObjectId,
  query: z.infer<typeof categorySessionsSchema>,
): Promise<{ category: CategoryView } & Page<SessionCard>> {
  const category = await Category.findOne({ _id: categoryId, active: true }).lean();
  if (!category) throw notFound('Category not found.');
  const rows = await sessionRows({ category: categoryId }, deps.now(), [
    ...sortStages(query.sort),
    { $skip: (query.page - 1) * query.limit },
    { $limit: query.limit + 1 },
  ]);
  return { category: toCategoryView(category), ...toPage(rows.map(toSessionCard), query) };
}

// ---------------------------------------------------------------- sessions, slots, tutors

/** A session's page. Signed in, it also says the viewer's reaction and whether they follow the tutor. */
export async function getSession(deps: Deps, sessionId: Types.ObjectId, viewerId: string | null = null): Promise<SessionDetail> {
  const [row] = await sessionRows({ _id: sessionId }, deps.now(), []);
  if (!row) throw notFound('Session not found.');
  if (!viewerId) return toSessionDetail(row);
  const tutorId = String(row.tutorDoc._id);
  const [mine, followed] = await Promise.all([myReactions(viewerId, [row._id]), followedAmong(viewerId, [tutorId])]);
  return toSessionDetail(row, {
    mine: mine.get(String(row._id)) ?? null,
    following: viewerId === tutorId ? null : followed.has(tutorId),
  });
}

/**
 * The session's topics a learner can still see on its page (each a slot with its own title,
 * description and price): not cancelled and not over, soonest first.
 */
export async function listSessionSlots(deps: Deps, sessionId: Types.ObjectId): Promise<SlotView[]> {
  const now = deps.now();
  const [visible] = await sessionRows({ _id: sessionId }, now, [{ $project: { _id: 1, priceHoney: 1 } }]);
  if (!visible) throw notFound('Session not found.');
  const slots = await Slot.find({ session: sessionId, status: { $in: ['scheduled', 'live'] }, endsAt: { $gt: now } })
    .sort({ startsAt: 1 })
    .limit(100)
    .lean();
  return slots.map((s) => toSlotView(s, visible.priceHoney));
}

export async function getTutorProfile(
  deps: Deps,
  tutorId: Types.ObjectId,
  viewerId: string | null = null,
): Promise<{ tutor: PublicUser; sessions: SessionCard[]; following: boolean | null }> {
  const tutor = await User.findOne({ _id: tutorId, status: 'active', roles: 'tutor' }).select(TUTOR_PUBLIC_FIELDS).lean();
  if (!tutor) throw notFound('Tutor not found.');
  const rows = await sessionRows({ tutor: tutorId }, deps.now(), [...sortStages('recommended'), { $limit: 50 }]);
  // Null for guests and on one's own page: there is nothing to follow.
  const following =
    viewerId && viewerId !== String(tutorId) ? (await followedAmong(viewerId, [tutorId])).has(String(tutorId)) : null;
  return { tutor: toPublicUser(tutor), sessions: rows.map(toSessionCard), following };
}

// ---------------------------------------------------------------- featured tutors

export const featuredSchema = z.object({
  category: objectIdSchema.optional(),
  limit: z.coerce.number().int().min(1).max(20).default(10),
});

/**
 * The admin's picks for a category (or across all categories) while they're within their date
 * window; when there are none, the tutors with the best rating × sessions done.
 */
export async function featuredTutors(
  deps: Deps,
  query: z.infer<typeof featuredSchema>,
): Promise<{ source: 'manual' | 'auto'; tutors: TutorCard[] }> {
  const now = deps.now();
  const categoryFilter = query.category ? { category: query.category } : {};
  if (query.category && !(await Category.exists({ _id: query.category, active: true }))) {
    throw notFound('Category not found.');
  }

  const picks = await FeaturedTutor.find({
    ...categoryFilter,
    active: true,
    $and: [
      { $or: [{ startsAt: null }, { startsAt: { $lte: now } }] },
      { $or: [{ endsAt: null }, { endsAt: { $gt: now } }] },
    ],
  })
    .sort({ sortOrder: 1, createdAt: 1 })
    .lean();
  if (picks.length > 0) {
    const order = [...new Set(picks.map((p) => String(p.tutor)))];
    const tutors = await User.find({ _id: { $in: order }, status: 'active', roles: 'tutor' }).select(TUTOR_PUBLIC_FIELDS).lean();
    const byId = new Map(tutors.map((t) => [String(t._id), t]));
    const ordered = order.flatMap((id) => (byId.has(id) ? [byId.get(id)!] : [])).slice(0, query.limit);
    if (ordered.length > 0) return { source: 'manual', tutors: ordered.map(toTutorCard) };
  }

  // Automatic: tutors teaching an active session (in this category), best rating × sessions first.
  const teaching = await TutoringSession.aggregate<{ _id: Types.ObjectId }>([
    { $match: { active: true, ...categoryFilter } },
    ...visibleStages,
    { $group: { _id: '$tutor' } },
  ]);
  const tutors = await User.aggregate<TutorRow>([
    { $match: { _id: { $in: teaching.map((t) => t._id) } } },
    {
      $addFields: {
        _score: {
          $multiply: [{ $ifNull: ['$tutorProfile.ratingAvg', 0] }, { $ifNull: ['$tutorProfile.sessionsDone', 0] }],
        },
      },
    },
    { $sort: { _score: -1, 'tutorProfile.ratingCount': -1, createdAt: 1, _id: 1 } },
    { $limit: query.limit },
    { $project: TUTOR_PUBLIC_FIELDS },
  ]);
  return { source: 'auto', tutors: tutors.map(toTutorCard) };
}

// ---------------------------------------------------------------- search

export const searchSchema = z.object({
  q: z.string().trim().min(2, 'Type at least 2 characters.').max(100),
  category: objectIdSchema.optional(),
  limit: z.coerce.number().int().min(1).max(50).default(20),
});

const MAX_SEARCH_CANDIDATES = 200;

/**
 * Searches sessions (title, skills, description, tutor name) and tutors (name, headline, skills).
 * Every word must match, anywhere and in part ("calc" finds "Calculus"). Sessions are ranked by
 * where the words hit: title, then skills and tutor name, then description.
 */
export async function search(
  deps: Deps,
  query: z.infer<typeof searchSchema>,
): Promise<{ sessions: SessionCard[]; tutors: TutorCard[] }> {
  const tokens = searchTokens(query.q);
  if (tokens.length === 0) return { sessions: [], tutors: [] };

  const rows = await sessionRows(
    {
      ...(query.category ? { category: query.category } : {}),
      $and: tokens.map((t) => ({ searchText: { $regex: escapeRegex(t) } })),
    },
    deps.now(),
    [{ $limit: MAX_SEARCH_CANDIDATES }],
  );

  const rank = (row: SessionRow) => {
    const title = normalizeSearchText(row.title);
    const skills = normalizeSearchText(row.skills.join(' '));
    const tutor = normalizeSearchText(row.tutorDoc.fullName);
    let score = row.nextSlot ? 1 : 0;
    for (const t of tokens) score += title.includes(t) ? 6 : skills.includes(t) || tutor.includes(t) ? 4 : 2;
    return score;
  };
  const sessions = rows
    .map((row) => ({ row, score: rank(row) }))
    .sort((a, b) => b.score - a.score || (b.row.ratingAvg ?? 0) - (a.row.ratingAvg ?? 0))
    .slice(0, query.limit)
    .map(({ row }) => toSessionCard(row));

  const tutors = await User.find({
    status: 'active',
    roles: 'tutor',
    $and: tokens.map((t) => {
      const pattern = new RegExp(escapeRegex(t), 'i');
      return { $or: [{ fullName: pattern }, { 'tutorProfile.headline': pattern }, { 'tutorProfile.skills': pattern }] };
    }),
  })
    .select(TUTOR_PUBLIC_FIELDS)
    .sort({ 'tutorProfile.ratingAvg': -1, _id: 1 })
    .limit(10)
    .lean();

  return { sessions, tutors: tutors.map(toTutorCard) };
}
