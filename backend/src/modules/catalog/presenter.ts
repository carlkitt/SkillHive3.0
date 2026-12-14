import type { CategoryDoc } from '../../models/category.js';
import { REACTION_KINDS, type ReactionKind } from '../../models/reaction.js';
import type { SlotDoc, SlotMode } from '../../models/slot.js';
import type { TutoringSessionDoc } from '../../models/tutoring-session.js';
import type { SessionPictureSize } from '../files/storage.js';
import { toPublicUser, type PublicUser, type PublicUserSource } from '../users/presenter.js';

/** The user fields the catalog loads for a tutor: public ones only (no wallet, GCash or hash). */
export const TUTOR_PUBLIC_FIELDS = {
  username: 1,
  fullName: 1,
  avatarPath: 1,
  roles: 1,
  level: 1,
  college: 1,
  course: 1,
  yearLevel: 1,
  bio: 1,
  equipped: 1,
  'tutorProfile.headline': 1,
  'tutorProfile.skills': 1,
  'tutorProfile.categories': 1,
  'tutorProfile.ratingAvg': 1,
  'tutorProfile.ratingCount': 1,
  'tutorProfile.sessionsDone': 1,
  'tutorProfile.followerCount': 1,
} as const;

// ---------------------------------------------------------------- pictures and reactions

type SessionImage = TutoringSessionDoc['images'][number];

export interface SessionImageView {
  id: string;
  /** For feed cards and lists (at most 1080 px wide). Clients prefix their API host. */
  cardUrl: string;
  /** For the full-screen viewer (at most 2048 px). */
  fullUrl: string;
  width: number;
  height: number;
  /** #rrggbb, painted in the picture's space while it loads. */
  color: string;
}

export function sessionImageUrl(name: string, size: SessionPictureSize): string {
  return `/api/v1/files/sessions/${name}-${size}.webp`;
}

export function toSessionImageView(image: SessionImage): SessionImageView {
  return {
    id: String(image._id),
    cardUrl: sessionImageUrl(image.name, 'card'),
    fullUrl: sessionImageUrl(image.name, 'full'),
    width: image.width,
    height: image.height,
    color: image.color,
  };
}

export interface ReactionSummary {
  total: number;
  counts: Record<ReactionKind, number>;
  /** The most-used kinds, at most 3, for the little row of faces. */
  top: ReactionKind[];
  /** The signed-in user's own reaction; null for guests and for no reaction. */
  mine: ReactionKind | null;
}

type ReactionCountsSource = Partial<Record<ReactionKind, number | null>> | null | undefined;

export function toReactionSummary(counts: ReactionCountsSource, mine: ReactionKind | null = null): ReactionSummary {
  const all = Object.fromEntries(REACTION_KINDS.map((k) => [k, Math.max(0, counts?.[k] ?? 0)])) as Record<ReactionKind, number>;
  const top = REACTION_KINDS.filter((k) => all[k] > 0)
    // Stable: equal counts keep the list's order (like first).
    .sort((a, b) => all[b] - all[a])
    .slice(0, 3);
  return { total: REACTION_KINDS.reduce((sum, k) => sum + all[k], 0), counts: all, top, mine };
}

export type TutorRow = PublicUserSource;

export interface CategoryView {
  id: string;
  slug: string;
  name: string;
  description?: string;
  icon: string;
  color: string;
}

export function toCategoryView(c: Pick<CategoryDoc, '_id' | 'slug' | 'name' | 'description' | 'icon' | 'color'>): CategoryView {
  return {
    id: String(c._id),
    slug: c.slug,
    name: c.name,
    description: c.description ?? undefined,
    icon: c.icon ?? 'hexagon',
    color: c.color ?? '#F7A21B',
  };
}

export interface SlotView {
  id: string;
  sessionId: string;
  startsAt: string;
  endsAt: string;
  /** The topic's title. */
  topic?: string;
  /** What the topic covers. */
  description?: string;
  /** What one seat costs. Absent only on a slot opened before topics had prices, where the caller had no session price to give. */
  priceHoney?: number;
  mode: SlotMode;
  /** Where a face-to-face class meets; absent for online slots. */
  venue?: string;
  capacity: number;
  seatsLeft: number;
  full: boolean;
  status: string;
  /** When the tutor went live (live and finished slots). */
  liveStartedAt?: string;
}

type SlotRow = Pick<
  SlotDoc,
  '_id' | 'session' | 'startsAt' | 'endsAt' | 'topic' | 'mode' | 'venue' | 'capacity' | 'bookedCount' | 'status' | 'liveStartedAt'
> &
  Partial<Pick<SlotDoc, 'description' | 'priceHoney'>>;

/** `sessionPrice` prices a slot opened before topics had their own prices. */
export function toSlotView(s: SlotRow, sessionPrice?: number | null): SlotView {
  const seatsLeft = Math.max(0, s.capacity - s.bookedCount);
  return {
    id: String(s._id),
    sessionId: String(s.session),
    startsAt: s.startsAt.toISOString(),
    endsAt: s.endsAt.toISOString(),
    topic: s.topic ?? undefined,
    description: s.description ?? undefined,
    priceHoney: s.priceHoney ?? sessionPrice ?? undefined,
    mode: s.mode,
    venue: s.mode === 'face_to_face' ? (s.venue ?? undefined) : undefined,
    capacity: s.capacity,
    seatsLeft,
    full: seatsLeft === 0,
    status: s.status,
    liveStartedAt: s.liveStartedAt?.toISOString(),
  };
}

/** A session as the catalog aggregation returns it: with its tutor, category and next open slot. */
export interface SessionRow
  extends Pick<
    TutoringSessionDoc,
    | '_id'
    | 'title'
    | 'description'
    | 'skills'
    | 'priceHoney'
    | 'ratingAvg'
    | 'ratingCount'
    | 'completedCount'
    | 'category'
    | 'images'
    | 'reactions'
  > {
  tutorDoc: TutorRow;
  categoryDoc: Pick<CategoryDoc, '_id' | 'slug' | 'name' | 'description' | 'icon' | 'color'>;
  nextSlot?: SlotRow | null;
}

export interface TutorCard {
  id: string;
  fullName: string;
  initials: string;
  avatarUrl: string | null;
  beeType: PublicUser['beeType'];
  course?: string;
  yearLevel?: number;
  ratingAvg?: number;
  ratingCount: number;
  sessionsDone: number;
  followerCount: number;
}

export function toTutorCard(t: TutorRow): TutorCard {
  const p = toPublicUser(t);
  return {
    id: p.id,
    fullName: p.fullName,
    initials: p.initials,
    avatarUrl: p.avatarUrl,
    beeType: p.beeType,
    course: p.course,
    yearLevel: p.yearLevel,
    ratingAvg: p.tutor?.ratingAvg,
    ratingCount: p.tutor?.ratingCount ?? 0,
    sessionsDone: p.tutor?.sessionsDone ?? 0,
    followerCount: p.tutor?.followerCount ?? 0,
  };
}

export interface SessionCard {
  id: string;
  title: string;
  /** The lowest price among its open topics ("from"); 0 before its first topic opens. */
  priceHoney: number;
  skills: string[];
  category: Pick<CategoryView, 'id' | 'name' | 'color' | 'icon'>;
  ratingAvg?: number;
  ratingCount: number;
  completedCount: number;
  tutor: TutorCard;
  /** The soonest slot that still has a seat, or null. */
  nextSlot: SlotView | null;
  /** The first picture, card size, for a small square in lists; null without pictures. */
  cover: string | null;
}

export function toSessionCard(row: SessionRow): SessionCard {
  const category = toCategoryView(row.categoryDoc);
  const cover = row.images?.[0];
  return {
    id: String(row._id),
    title: row.title,
    priceHoney: row.priceHoney ?? 0,
    skills: row.skills,
    category: { id: category.id, name: category.name, color: category.color, icon: category.icon },
    ratingAvg: row.ratingAvg ?? undefined,
    ratingCount: row.ratingCount,
    completedCount: row.completedCount,
    tutor: toTutorCard(row.tutorDoc),
    nextSlot: row.nextSlot ? toSlotView(row.nextSlot, row.priceHoney) : null,
    cover: cover ? sessionImageUrl(cover.name, 'card') : null,
  };
}

export interface SessionDetail extends Omit<SessionCard, 'tutor'> {
  description: string;
  tutor: PublicUser;
  images: SessionImageView[];
  reactions: ReactionSummary;
  /** Whether the signed-in user follows the tutor; null for guests and for the tutor themself. */
  following: boolean | null;
}

/** What only a signed-in viewer adds to a session or tutor page. */
export interface ViewerExtras {
  mine?: ReactionKind | null;
  following?: boolean | null;
}

export function toSessionDetail(row: SessionRow, viewer: ViewerExtras = {}): SessionDetail {
  return {
    ...toSessionCard(row),
    description: row.description ?? '',
    tutor: toPublicUser(row.tutorDoc),
    images: (row.images ?? []).map(toSessionImageView),
    reactions: toReactionSummary(row.reactions, viewer.mine ?? null),
    following: viewer.following ?? null,
  };
}
