import { Types, type ClientSession } from 'mongoose';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { withTransaction } from '../../db/connect.js';
import { duplicateKeyField } from '../../db/errors.js';
import { badRequest, notFound } from '../../lib/errors.js';
import { toPage, type Page, type PageQuery } from '../../http/validate.js';
import { Follow } from '../../models/follow.js';
import { User } from '../../models/user.js';
import { TUTOR_PUBLIC_FIELDS, toTutorCard, type TutorCard } from '../catalog/presenter.js';
import { notify } from '../notifications/notifications.service.js';

/**
 * Following tutors (FEED_PLAN): a follower hears about the tutor's new sessions and times, and
 * sees them in the feed's Following tab. The tutor's follower count changes in the same
 * transaction as the follow, with filters that make a repeat change nothing, so taps sent many
 * times at once still count once.
 */

export const followSchema = z.object({ notify: z.boolean().optional() }).strict();
export const followSettingsSchema = z.object({ notify: z.boolean() }).strict();

export interface FollowState {
  tutorId: string;
  following: boolean;
  /** Whether new posts notify; false when not following. */
  notify: boolean;
  followerCount: number;
}

async function followableTutor(tutorId: Types.ObjectId) {
  const tutor = await User.findOne({ _id: tutorId, status: 'active', roles: 'tutor' }).select({ _id: 1 }).lean();
  if (!tutor) throw notFound('Tutor not found.');
  return tutor;
}

async function stateOf(userId: string, tutorId: Types.ObjectId): Promise<FollowState> {
  const [follow, tutor] = await Promise.all([
    Follow.findOne({ follower: userId, tutor: tutorId }).select({ active: 1, notify: 1 }).lean(),
    User.findById(tutorId).select({ 'tutorProfile.followerCount': 1 }).lean(),
  ]);
  const following = Boolean(follow?.active);
  return {
    tutorId: String(tutorId),
    following,
    notify: following && Boolean(follow?.notify),
    followerCount: tutor?.tutorProfile?.followerCount ?? 0,
  };
}

const bumpFollowers = (tutorId: Types.ObjectId, by: 1 | -1, session: ClientSession) =>
  User.updateOne({ _id: tutorId }, { $inc: { 'tutorProfile.followerCount': by } }, { session });

/** Follows a tutor; following again changes nothing (but may set `notify`). */
export async function followTutor(
  deps: Deps,
  userId: string,
  tutorId: Types.ObjectId,
  input: z.infer<typeof followSchema>,
): Promise<FollowState> {
  if (String(tutorId) === userId) throw badRequest('cannot_follow_self', 'You can’t follow yourself.');
  await followableTutor(tutorId);
  const now = deps.now();
  const follower = new Types.ObjectId(userId);

  let firstTime = false;
  try {
    firstTime = await withTransaction(async (session) => {
      const existing = await Follow.findOne({ follower, tutor: tutorId }).session(session).lean();
      if (!existing) {
        await Follow.create([{ follower, tutor: tutorId, active: true, notify: input.notify ?? true, followedAt: now }], { session });
        await bumpFollowers(tutorId, 1, session);
        return true;
      }
      const notifySet = input.notify === undefined ? {} : { notify: input.notify };
      if (!existing.active) {
        // Back after unfollowing: counted again, but the tutor isn't told a second time.
        const flipped = await Follow.updateOne(
          { _id: existing._id, active: false },
          { $set: { active: true, followedAt: now, ...notifySet } },
          { session },
        );
        if (flipped.modifiedCount === 1) await bumpFollowers(tutorId, 1, session);
      } else if (input.notify !== undefined && existing.notify !== input.notify) {
        await Follow.updateOne({ _id: existing._id }, { $set: notifySet }, { session });
      }
      return false;
    });
  } catch (err) {
    // Two first follows at once: the other one created it and counted it.
    if (duplicateKeyField(err) !== 'follower') throw err;
  }

  if (firstTime) {
    const me = await User.findById(userId).select({ fullName: 1 }).lean();
    await notify(deps, tutorId, {
      type: 'tutor.followed',
      title: 'New follower',
      body: `${me?.fullName ?? 'Someone'} started following you.`,
      data: { followerId: userId },
    });
  }
  return stateOf(userId, tutorId);
}

export async function unfollowTutor(userId: string, tutorId: Types.ObjectId): Promise<FollowState> {
  await withTransaction(async (session) => {
    const done = await Follow.updateOne({ follower: userId, tutor: tutorId, active: true }, { $set: { active: false } }, { session });
    if (done.modifiedCount === 1) await bumpFollowers(tutorId, -1, session);
  });
  return stateOf(userId, tutorId);
}

/** Mute or unmute a tutor's posts without unfollowing. */
export async function setFollowNotify(userId: string, tutorId: Types.ObjectId, input: z.infer<typeof followSettingsSchema>): Promise<FollowState> {
  const done = await Follow.updateOne({ follower: userId, tutor: tutorId, active: true }, { $set: { notify: input.notify } });
  if (done.matchedCount === 0) throw notFound('You don’t follow this tutor.');
  return stateOf(userId, tutorId);
}

export interface FollowingEntry {
  tutor: TutorCard;
  notify: boolean;
  followedAt: string;
}

/** The tutors I follow, newest first. Tutors who stopped teaching or were deactivated drop out. */
export async function listFollowing(userId: string, query: PageQuery): Promise<Page<FollowingEntry>> {
  const rows = await Follow.aggregate<{ notify: boolean; followedAt: Date; tutorDoc: Parameters<typeof toTutorCard>[0] }>([
    { $match: { follower: new Types.ObjectId(userId), active: true } },
    { $sort: { followedAt: -1, _id: -1 } },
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
    { $skip: (query.page - 1) * query.limit },
    { $limit: query.limit + 1 },
  ]);
  const page = toPage(rows, query);
  return {
    ...page,
    items: page.items.map((r) => ({ tutor: toTutorCard(r.tutorDoc), notify: r.notify, followedAt: r.followedAt.toISOString() })),
  };
}

/** Which of these tutors the user follows (for cards and pages). */
export async function followedAmong(userId: string, tutorIds: (Types.ObjectId | string)[]): Promise<Set<string>> {
  if (tutorIds.length === 0) return new Set();
  const rows = await Follow.find({ follower: userId, tutor: { $in: tutorIds }, active: true }).select({ tutor: 1 }).lean();
  return new Set(rows.map((r) => String(r.tutor)));
}

/** Every tutor the user follows (the feed's Following tab). */
export async function followedTutorIds(userId: string): Promise<Types.ObjectId[]> {
  const rows = await Follow.find({ follower: userId, active: true }).select({ tutor: 1 }).lean();
  return rows.map((r) => r.tutor);
}

/**
 * Followers to tell about a tutor's new post: following, not muted, and still active. Ordered
 * by ID so the notifications go out in a stable order.
 */
export async function followersToNotify(tutorId: Types.ObjectId | string): Promise<Types.ObjectId[]> {
  const follows = await Follow.find({ tutor: tutorId, active: true, notify: true }).select({ follower: 1 }).lean();
  if (follows.length === 0) return [];
  const users = await User.find({ _id: { $in: follows.map((f) => f.follower) }, status: 'active' }).select({ _id: 1 }).sort({ _id: 1 }).lean();
  return users.map((u) => u._id);
}
