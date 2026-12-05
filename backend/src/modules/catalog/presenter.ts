import type { CategoryDoc } from '../../models/category.js';
import type { SlotDoc, SlotMode } from '../../models/slot.js';
import type { TutoringSessionDoc } from '../../models/tutoring-session.js';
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
} as const;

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
  topic?: string;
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
>;

export function toSlotView(s: SlotRow): SlotView {
  const seatsLeft = Math.max(0, s.capacity - s.bookedCount);
  return {
    id: String(s._id),
    sessionId: String(s.session),
    startsAt: s.startsAt.toISOString(),
    endsAt: s.endsAt.toISOString(),
    topic: s.topic ?? undefined,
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
    '_id' | 'title' | 'description' | 'skills' | 'priceHoney' | 'ratingAvg' | 'ratingCount' | 'completedCount' | 'category'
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
  };
}

export interface SessionCard {
  id: string;
  title: string;
  priceHoney: number;
  skills: string[];
  category: Pick<CategoryView, 'id' | 'name' | 'color' | 'icon'>;
  ratingAvg?: number;
  ratingCount: number;
  completedCount: number;
  tutor: TutorCard;
  /** The soonest slot that still has a seat, or null. */
  nextSlot: SlotView | null;
}

export function toSessionCard(row: SessionRow): SessionCard {
  const category = toCategoryView(row.categoryDoc);
  return {
    id: String(row._id),
    title: row.title,
    priceHoney: row.priceHoney,
    skills: row.skills,
    category: { id: category.id, name: category.name, color: category.color, icon: category.icon },
    ratingAvg: row.ratingAvg ?? undefined,
    ratingCount: row.ratingCount,
    completedCount: row.completedCount,
    tutor: toTutorCard(row.tutorDoc),
    nextSlot: row.nextSlot ? toSlotView(row.nextSlot) : null,
  };
}

export interface SessionDetail extends Omit<SessionCard, 'tutor'> {
  description: string;
  tutor: PublicUser;
}

export function toSessionDetail(row: SessionRow): SessionDetail {
  return { ...toSessionCard(row), description: row.description ?? '', tutor: toPublicUser(row.tutorDoc) };
}
