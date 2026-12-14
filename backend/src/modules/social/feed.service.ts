import { Types, type PipelineStage } from 'mongoose';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { badRequest, unauthorized } from '../../lib/errors.js';
import { TutoringSession } from '../../models/tutoring-session.js';
import { User } from '../../models/user.js';
import { visibleStages } from '../catalog/catalog.service.js';
import {
  toReactionSummary,
  toSessionCard,
  toSessionImageView,
  toSlotView,
  type ReactionSummary,
  type SessionCard,
  type SessionImageView,
  type SessionRow,
  type SlotView,
} from '../catalog/presenter.js';
import { notify } from '../notifications/notifications.service.js';
import { topReviews, type ReviewView } from '../reviews/reviews.service.js';
import { followedAmong, followedTutorIds, followersToNotify } from './follows.service.js';
import { myReactions } from './reactions.service.js';

/**
 * The session feed on Home (FEED_PLAN). One post per session, newest first: a session is posted
 * when its first times open and moves back to the top when more are added (F1, F2). Pages are
 * read by cursor, the last post's (postedAt, id), so posts arriving meanwhile never repeat or
 * skip a card.
 */

export const FEED_TABS = ['all', 'following'] as const;

export const feedSchema = z.object({
  tab: z.enum(FEED_TABS).default('all'),
  cursor: z.string().max(100).optional(),
  limit: z.coerce.number().int().min(1).max(20).default(10),
});

/** How much of the description a card shows before "See more". */
export const FEED_DESCRIPTION_CHARS = 300;
/** Open times shown on a card; the rest are counted. */
const FEED_SLOTS = 3;
/** Followers hear about a session's posts at most this often (F5). */
export const FOLLOWER_NOTIFY_GAP_MS = 6 * 60 * 60 * 1000;

export interface FeedPost {
  kind: 'new_session' | 'new_times';
  at: string;
  /** How many times that post opened. */
  newTimes: number;
}

export interface FeedItem extends SessionCard {
  description: string;
  /** True when `description` was cut to fit the card. */
  descriptionTruncated: boolean;
  images: SessionImageView[];
  post: FeedPost;
  /** Whether the signed-in user follows the tutor; null for guests and on their own posts. */
  following: boolean | null;
  /** The next open times with a seat (at most 3), soonest first. */
  openSlots: SlotView[];
  /** Open times beyond those. */
  moreOpenSlots: number;
  reactions: ReactionSummary;
  topReview: ReviewView | null;
}

export interface FeedPage {
  items: FeedItem[];
  /** Pass back as ?cursor= for the next page; null at the end. */
  nextCursor: string | null;
}

interface Cursor {
  postedAt: Date;
  id: Types.ObjectId;
}

function encodeCursor(postedAt: Date, id: Types.ObjectId): string {
  return Buffer.from(`${postedAt.getTime()}.${String(id)}`).toString('base64url');
}

function decodeCursor(value: string): Cursor {
  const match = /^(\d{1,15})\.([a-f0-9]{24})$/.exec(Buffer.from(value, 'base64url').toString());
  if (!match) throw badRequest('invalid_cursor', 'That page marker is not valid. Reload the feed.');
  return { postedAt: new Date(Number(match[1])), id: new Types.ObjectId(match[2]) };
}

/** Cuts at a word boundary near the limit. */
function excerpt(text: string): { text: string; truncated: boolean } {
  if (text.length <= FEED_DESCRIPTION_CHARS) return { text, truncated: false };
  const cut = text.slice(0, FEED_DESCRIPTION_CHARS);
  const space = cut.lastIndexOf(' ');
  return { text: (space > FEED_DESCRIPTION_CHARS * 0.6 ? cut.slice(0, space) : cut).trimEnd(), truncated: true };
}

type FeedRow = SessionRow & {
  postedAt: Date;
  post?: { kind?: FeedPost['kind'] | null; newTimes?: number | null } | null;
  openSlots: Parameters<typeof toSlotView>[0][];
};

const EPOCH = new Date(0);

export async function getFeed(deps: Deps, viewerId: string | null, query: z.infer<typeof feedSchema>): Promise<FeedPage> {
  const now = deps.now();
  const match: Record<string, unknown> = { active: true, postedAt: { $gt: EPOCH } };
  if (query.tab === 'following') {
    if (!viewerId) throw unauthorized('Log in to see the tutors you follow.');
    const tutors = await followedTutorIds(viewerId);
    if (tutors.length === 0) return { items: [], nextCursor: null };
    match['tutor'] = { $in: tutors };
  }
  if (query.cursor) {
    const cursor = decodeCursor(query.cursor);
    match['postedAt'] = { $gt: EPOCH, $lte: cursor.postedAt };
    match['$nor'] = [{ postedAt: cursor.postedAt, _id: { $gte: cursor.id } }];
  }

  const pipeline: PipelineStage[] = [
    { $match: match },
    { $sort: { postedAt: -1, _id: -1 } },
    // Hidden tutors and categories drop out here, before the limit, so a page is never short
    // while there are more posts. The stages run lazily, only as far as the limit needs.
    ...visibleStages,
    { $limit: query.limit + 1 },
    {
      $lookup: {
        from: 'slots',
        localField: '_id',
        foreignField: 'session',
        as: 'openSlots',
        pipeline: [
          { $match: { status: 'scheduled', startsAt: { $gt: now }, $expr: { $lt: ['$bookedCount', '$capacity'] } } },
          { $sort: { startsAt: 1 } },
          { $limit: 100 },
        ],
      },
    },
    { $project: { searchText: 0 } },
  ];
  const rows = await TutoringSession.aggregate<FeedRow>(pipeline);
  const hasMore = rows.length > query.limit;
  const page = rows.slice(0, query.limit);

  const sessionIds = page.map((r) => r._id);
  const [reviews, mine, followed] = await Promise.all([
    topReviews(sessionIds),
    viewerId ? myReactions(viewerId, sessionIds) : Promise.resolve(new Map<string, never>()),
    viewerId ? followedAmong(viewerId, page.map((r) => r.tutorDoc._id)) : Promise.resolve(new Set<string>()),
  ]);

  const items = page.map((row): FeedItem => {
    const id = String(row._id);
    const tutorId = String(row.tutorDoc._id);
    const { text, truncated } = excerpt(row.description ?? '');
    return {
      ...toSessionCard({ ...row, nextSlot: row.openSlots[0] ?? null }),
      description: text,
      descriptionTruncated: truncated,
      images: (row.images ?? []).map(toSessionImageView),
      post: {
        kind: row.post?.kind ?? 'new_session',
        at: row.postedAt.toISOString(),
        newTimes: row.post?.newTimes ?? 0,
      },
      following: viewerId && viewerId !== tutorId ? followed.has(tutorId) : null,
      openSlots: row.openSlots.slice(0, FEED_SLOTS).map((s) => toSlotView(s, row.priceHoney)),
      moreOpenSlots: Math.max(0, row.openSlots.length - FEED_SLOTS),
      reactions: toReactionSummary(row.reactions, mine.get(id) ?? null),
      topReview: reviews.get(id) ?? null,
    };
  });

  const last = page.at(-1);
  return { items, nextCursor: hasMore && last ? encodeCursor(last.postedAt, last._id) : null };
}

/**
 * Posts sessions that have times but were never posted: those from before the feed, and those
 * the v1 import made. Each goes into the feed at its newest slot's creation time, and nobody is
 * told. Safe to run on every start: it only touches sessions without `postedAt`.
 */
export async function backfillPosts(): Promise<number> {
  const rows = await TutoringSession.aggregate<{ _id: Types.ObjectId; newest: Date; count: number }>([
    { $match: { postedAt: null } },
    {
      $lookup: {
        from: 'slots',
        localField: '_id',
        foreignField: 'session',
        as: 'slots',
        pipeline: [{ $group: { _id: null, newest: { $max: '$createdAt' }, count: { $sum: 1 } } }],
      },
    },
    { $unwind: '$slots' },
    { $project: { newest: '$slots.newest', count: '$slots.count' } },
  ]);
  if (rows.length === 0) return 0;
  const result = await TutoringSession.bulkWrite(
    rows.map((r) => ({
      updateOne: {
        filter: { _id: r._id, postedAt: null },
        update: { $set: { postedAt: r.newest, post: { kind: 'new_session' as const, newTimes: r.count } } },
      },
    })),
  );
  return result.modifiedCount;
}

/**
 * Tells a tutor's followers about a post (F5), at most once per session every 6 hours, never
 * the muted ones. Called after the slots are saved; a failure here is logged, never undoes them.
 */
export async function announcePost(deps: Deps, tutorId: string, sessionId: Types.ObjectId): Promise<number> {
  try {
    const now = deps.now();
    const claimed = await TutoringSession.findOneAndUpdate(
      {
        _id: sessionId,
        active: true,
        $or: [{ followersNotifiedAt: null }, { followersNotifiedAt: { $lte: new Date(now.getTime() - FOLLOWER_NOTIFY_GAP_MS) } }],
      },
      { $set: { followersNotifiedAt: now } },
      { returnDocument: 'after', projection: { title: 1, post: 1 } },
    ).lean();
    if (!claimed) return 0;
    const followers = await followersToNotify(tutorId);
    if (followers.length === 0) return 0;
    const tutor = await User.findById(tutorId).select({ fullName: 1 }).lean();
    const name = tutor?.fullName ?? 'A tutor you follow';
    const times = claimed.post?.newTimes ?? 0;
    const isNew = claimed.post?.kind !== 'new_times';
    return await notify(deps, followers, {
      type: 'tutor.posted',
      title: isNew ? 'New session' : 'New times',
      body: isNew
        ? `${name} posted a new session: ${claimed.title}`
        : `${name} added ${times} new ${times === 1 ? 'time' : 'times'} to ${claimed.title}`,
      data: { sessionId: String(sessionId), tutorId },
    });
  } catch (err) {
    deps.logger.warn({ err, sessionId: String(sessionId) }, 'could not tell followers about a post');
    return 0;
  }
}
