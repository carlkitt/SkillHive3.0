import { Types } from 'mongoose';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { withTransaction } from '../../db/connect.js';
import { duplicateKeyField } from '../../db/errors.js';
import { conflict, forbidden, notFound } from '../../lib/errors.js';
import { pageSchema, toPage, type Page } from '../../http/validate.js';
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

async function toReviewViews(rows: ReviewDoc[]): Promise<ReviewView[]> {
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
  const review = await Review.findById(reviewId).select({ learner: 1 }).lean();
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
  const rows = await Review.find({ session: sessionId })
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

/** The learner's reviews of these bookings, for "Leave a review" vs "Reviewed" in My bookings. */
export async function reviewsForBookings(bookingIds: Types.ObjectId[]): Promise<Map<string, { id: string; rating: number; comment: string }>> {
  const rows = await Review.find({ booking: { $in: bookingIds } }).select({ booking: 1, rating: 1, comment: 1 }).lean();
  return new Map(rows.map((r) => [String(r.booking), { id: String(r._id), rating: r.rating, comment: r.comment }]));
}
