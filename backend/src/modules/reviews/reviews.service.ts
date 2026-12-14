import { Types } from 'mongoose';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { withTransaction } from '../../db/connect.js';
import { duplicateKeyField } from '../../db/errors.js';
import { conflict, forbidden, notFound } from '../../lib/errors.js';
import { objectIdSchema, pageSchema, toPage, type Page } from '../../http/validate.js';
import type { AdminContext } from '../admin/context.js';
import { recordAudit } from '../audit/audit.service.js';
import { Booking } from '../../models/booking.js';
import { Review, type ReviewDoc } from '../../models/review.js';
import { TutoringSession } from '../../models/tutoring-session.js';
import { User } from '../../models/user.js';
import { TUTOR_PUBLIC_FIELDS } from '../catalog/presenter.js';
import { track } from '../gamification/missions.service.js';
import { notify } from '../notifications/notifications.service.js';
import { toPublicUser, type PublicUser } from '../users/presenter.js';

/**
 * Reviews (proposal p. 12): only the learner of a completed booking can review it, once. The
 * session's and the tutor's averages change in the same transaction as the review is saved.
 */

export const reviewSchema = z.object({
  rating: z.number().int().min(1).max(5),
  comment: z.string().trim().max(1000).default(''),
});
export const sessionReviewsSchema = pageSchema.extend({ sort: z.enum(['recent', 'helpful']).default('recent') });

export interface ReviewView {
  id: string;
  bookingId: string;
  sessionId: string;
  tutorId: string;
  learner: PublicUser | null;
  rating: number;
  comment: string;
  helpfulCount: number;
  createdAt: string;
}

export async function toReviewViews(rows: ReviewDoc[]): Promise<ReviewView[]> {
  const learners = new Map(
    (await User.find({ _id: { $in: rows.map((r) => r.learner) } }).select(TUTOR_PUBLIC_FIELDS).lean()).map((u) => [String(u._id), u]),
  );
  return rows.map((r) => {
    const learner = learners.get(String(r.learner));
    return {
      id: String(r._id),
      bookingId: String(r.booking),
      sessionId: String(r.session),
      tutorId: String(r.tutor),
      learner: learner ? toPublicUser(learner) : null,
      rating: r.rating,
      comment: r.comment,
      helpfulCount: r.helpfulCount,
      createdAt: r.createdAt.toISOString(),
    };
  });
}

/** Adds one rating to a running average, in the update itself (no read-then-write race). */
function addRating(avgPath: string, countPath: string, rating: number) {
  const count = { $ifNull: [`$${countPath}`, 0] };
  const avg = { $ifNull: [`$${avgPath}`, 0] };
  return [
    {
      $set: {
        [avgPath]: { $divide: [{ $add: [{ $multiply: [avg, count] }, rating] }, { $add: [count, 1] }] },
        [countPath]: { $add: [count, 1] },
      },
    },
  ];
}

/**
 * Takes one rating back out of a running average (a hidden review). Not a recount: averages
 * imported from v1 have no reviews behind them, and a recount would wipe them.
 */
function removeRating(avgPath: string, countPath: string, rating: number) {
  const count = { $ifNull: [`$${countPath}`, 0] };
  const avg = { $ifNull: [`$${avgPath}`, 0] };
  const rest = { $divide: [{ $subtract: [{ $multiply: [avg, count] }, rating] }, { $subtract: [count, 1] }] };
  return [
    {
      $set: {
        [avgPath]: { $cond: [{ $lte: [count, 1] }, '$$REMOVE', { $min: [5, { $max: [0, rest] }] }] },
        [countPath]: { $max: [0, { $subtract: [count, 1] }] },
      },
    },
  ];
}

export async function reviewBooking(
  deps: Deps,
  learnerId: string,
  bookingId: Types.ObjectId,
  input: z.infer<typeof reviewSchema>,
): Promise<ReviewView> {
  const review = await withTransaction(async (session) => {
    const booking = await Booking.findOne({ _id: bookingId, learner: learnerId }).session(session).lean();
    if (!booking) throw notFound('Booking not found.');
    if (booking.status !== 'completed') throw conflict('booking_not_completed', 'You can review a session once it has ended.');
    let created: ReviewDoc;
    try {
      const [doc] = await Review.create(
        [
          {
            booking: booking._id,
            session: booking.session,
            tutor: booking.tutor,
            learner: booking.learner,
            rating: input.rating,
            comment: input.comment,
          },
        ],
        { session },
      );
      created = doc!.toObject();
    } catch (err) {
      if (duplicateKeyField(err) === 'booking') throw conflict('already_reviewed', 'You already reviewed this session.');
      throw err;
    }
    const asPipeline = { session, updatePipeline: true };
    await TutoringSession.updateOne({ _id: booking.session }, addRating('ratingAvg', 'ratingCount', input.rating), asPipeline);
    await User.updateOne({ _id: booking.tutor }, addRating('tutorProfile.ratingAvg', 'tutorProfile.ratingCount', input.rating), asPipeline);
    return created;
  }).catch((err: unknown) => {
    // Two submissions at once: the loser's transaction sees the winner's review.
    if (duplicateKeyField(err) === 'booking') throw conflict('already_reviewed', 'You already reviewed this session.');
    throw err;
  });

  const [view] = await toReviewViews([review]);
  const [learner, ts] = await Promise.all([
    User.findById(learnerId).select({ fullName: 1 }).lean(),
    TutoringSession.findById(review.session).select({ title: 1 }).lean(),
  ]);
  await notify(deps, review.tutor, {
    type: 'review.new',
    title: 'New review',
    body: `${learner?.fullName ?? 'A learner'} gave ${ts?.title ?? 'your session'} ${input.rating} out of 5.`,
    data: { reviewId: String(review._id), sessionId: String(review.session) },
  });
  await track(deps, learnerId, 'review_posted');
  return view!;
}

/** Toggles "Helpful" on someone else's review. */
export async function toggleHelpful(userId: string, reviewId: Types.ObjectId): Promise<{ helpful: boolean; helpfulCount: number }> {
  const review = await Review.findOne({ _id: reviewId, hiddenAt: null }).select({ learner: 1 }).lean();
  if (!review) throw notFound('Review not found.');
  if (String(review.learner) === userId) throw forbidden('You can’t mark your own review as helpful.');
  const me = new Types.ObjectId(userId);
  const added = await Review.findOneAndUpdate(
    { _id: reviewId, helpful: { $ne: me } },
    { $push: { helpful: me }, $inc: { helpfulCount: 1 } },
    { returnDocument: 'after', projection: { helpfulCount: 1 } },
  ).lean();
  if (added) return { helpful: true, helpfulCount: added.helpfulCount };
  const removed = await Review.findOneAndUpdate(
    { _id: reviewId, helpful: me },
    { $pull: { helpful: me }, $inc: { helpfulCount: -1 } },
    { returnDocument: 'after', projection: { helpfulCount: 1 } },
  ).lean();
  return { helpful: false, helpfulCount: removed?.helpfulCount ?? 0 };
}

/** A session's reviews (public, for guest browsing): newest or most helpful first. */
export async function listSessionReviews(
  sessionId: Types.ObjectId,
  query: z.infer<typeof sessionReviewsSchema>,
): Promise<Page<ReviewView> & { ratingAvg: number | null; ratingCount: number }> {
  const ts = await TutoringSession.findOne({ _id: sessionId, active: true }).select({ ratingAvg: 1, ratingCount: 1 }).lean();
  if (!ts) throw notFound('Session not found.');
  const rows = await Review.find({ session: sessionId, hiddenAt: null })
    .sort(query.sort === 'helpful' ? { helpfulCount: -1, createdAt: -1, _id: -1 } : { createdAt: -1, _id: -1 })
    .skip((query.page - 1) * query.limit)
    .limit(query.limit + 1)
    .lean();
  const page = toPage(rows, query);
  return {
    ...page,
    items: await toReviewViews(page.items),
    ratingAvg: ts.ratingCount ? Math.round((ts.ratingAvg ?? 0) * 100) / 100 : null,
    ratingCount: ts.ratingCount,
  };
}

/**
 * Each session's top review for its feed card: the most helpful one with words in it, else the
 * newest. Hidden reviews never show.
 */
export async function topReviews(sessionIds: Types.ObjectId[]): Promise<Map<string, ReviewView>> {
  if (sessionIds.length === 0) return new Map();
  const rows = await Review.aggregate<ReviewDoc>([
    { $match: { session: { $in: sessionIds }, hiddenAt: null } },
    { $addFields: { _hasWords: { $gt: [{ $strLenCP: '$comment' }, 0] } } },
    { $sort: { session: 1, _hasWords: -1, helpfulCount: -1, createdAt: -1, _id: -1 } },
    { $group: { _id: '$session', top: { $first: '$$ROOT' } } },
    { $replaceWith: '$top' },
    { $project: { _hasWords: 0 } },
  ]);
  const views = await toReviewViews(rows);
  return new Map(views.map((v) => [v.sessionId, v]));
}

// ---------------------------------------------------------------- admin: hiding reviews (F7)

export const adminReviewsSchema = pageSchema.extend({
  session: objectIdSchema.optional(),
  tutor: objectIdSchema.optional(),
  hidden: z.enum(['true', 'false']).optional(),
});
export const hideReviewSchema = z.object({ reason: z.string().trim().min(3, 'Say why, in a few words.').max(300) }).strict();

export interface AdminReviewView extends ReviewView {
  session: { id: string; title: string };
  tutor: { id: string; fullName: string };
  hidden: boolean;
  hiddenAt?: string;
  hiddenReason?: string;
}

async function toAdminReviewViews(rows: ReviewDoc[]): Promise<AdminReviewView[]> {
  const [views, sessions, tutors] = await Promise.all([
    toReviewViews(rows),
    TutoringSession.find({ _id: { $in: rows.map((r) => r.session) } }).select({ title: 1 }).lean(),
    User.find({ _id: { $in: rows.map((r) => r.tutor) } }).select({ fullName: 1 }).lean(),
  ]);
  const titles = new Map(sessions.map((s) => [String(s._id), s.title]));
  const names = new Map(tutors.map((u) => [String(u._id), u.fullName]));
  return rows.map((r, i) => ({
    ...views[i]!,
    session: { id: String(r.session), title: titles.get(String(r.session)) ?? '' },
    tutor: { id: String(r.tutor), fullName: names.get(String(r.tutor)) ?? '' },
    hidden: Boolean(r.hiddenAt),
    hiddenAt: r.hiddenAt?.toISOString(),
    hiddenReason: r.hiddenReason ?? undefined,
  }));
}

/** Every review, newest first, for the admin's Reviews page. */
export async function listAdminReviews(query: z.infer<typeof adminReviewsSchema>): Promise<Page<AdminReviewView>> {
  const filter: Record<string, unknown> = {};
  if (query.session) filter['session'] = query.session;
  if (query.tutor) filter['tutor'] = query.tutor;
  if (query.hidden) filter['hiddenAt'] = query.hidden === 'true' ? { $ne: null } : null;
  const rows = await Review.find(filter)
    .sort({ createdAt: -1, _id: -1 })
    .skip((query.page - 1) * query.limit)
    .limit(query.limit + 1)
    .lean();
  const page = toPage(rows, query);
  return { ...page, items: await toAdminReviewViews(page.items) };
}

/**
 * Hides or shows a review again. A hidden review leaves every list and the session's and the
 * tutor's ratings, in the same transaction as the change and its audit line.
 */
export async function setReviewHidden(
  deps: Deps,
  reviewId: Types.ObjectId,
  hide: { reason: string } | null,
  ctx: AdminContext,
): Promise<AdminReviewView> {
  const review = await withTransaction(async (session) => {
    const changed = await Review.findOneAndUpdate(
      hide ? { _id: reviewId, hiddenAt: null } : { _id: reviewId, hiddenAt: { $ne: null } },
      hide
        ? { $set: { hiddenAt: deps.now(), hiddenBy: new Types.ObjectId(ctx.adminId), hiddenReason: hide.reason } }
        : { $unset: { hiddenAt: 1, hiddenBy: 1, hiddenReason: 1 } },
      { returnDocument: 'after', session },
    ).lean();
    if (!changed) {
      if (!(await Review.exists({ _id: reviewId }).session(session))) throw notFound('Review not found.');
      throw conflict(hide ? 'already_hidden' : 'not_hidden', hide ? 'That review is already hidden.' : 'That review isn’t hidden.');
    }
    const asPipeline = { session, updatePipeline: true };
    const rating = hide ? removeRating : addRating;
    await TutoringSession.updateOne({ _id: changed.session }, rating('ratingAvg', 'ratingCount', changed.rating), asPipeline);
    await User.updateOne({ _id: changed.tutor }, rating('tutorProfile.ratingAvg', 'tutorProfile.ratingCount', changed.rating), asPipeline);
    await recordAudit(
      {
        actor: ctx.adminId,
        actorRoles: ['admin'],
        action: hide ? 'review.hidden' : 'review.unhidden',
        target: { kind: 'review', id: reviewId },
        details: { sessionId: String(changed.session), rating: changed.rating, ...(hide ? { reason: hide.reason } : {}) },
        ...ctx.meta,
      },
      session,
    );
    return changed;
  });
  const [view] = await toAdminReviewViews([review]);
  return view!;
}

/** The learner's reviews of these bookings, for "Leave a review" vs "Reviewed" in My bookings. */
export async function reviewsForBookings(bookingIds: Types.ObjectId[]): Promise<Map<string, { id: string; rating: number; comment: string }>> {
  const rows = await Review.find({ booking: { $in: bookingIds } }).select({ booking: 1, rating: 1, comment: 1 }).lean();
  return new Map(rows.map((r) => [String(r.booking), { id: String(r._id), rating: r.rating, comment: r.comment }]));
}
