import type { Types } from 'mongoose';
import { initialsOf } from '../../lib/text.js';
import type { Role } from '../../models/common.js';
import type { UserDoc } from '../../models/user.js';

/**
 * The only two shapes a user ever leaves the API in. Both are built field by field, so a new
 * field on the model (or a stray password hash) is never sent unless it is added here.
 */

export type UserSource = Omit<UserDoc, 'passwordHash'> & {
  _id: Types.ObjectId;
  createdAt?: Date | null;
};

const opt = <T>(value: T | null | undefined): T | undefined => value ?? undefined;

/** Stored "avatars/x.webp" → "/api/v1/files/avatars/x.webp"; clients prefix their API host. */
export function avatarUrl(stored: string | null | undefined): string | null {
  return stored ? `/api/v1/files/${stored}` : null;
}

/** Forager Bees teach, Apprentice Bees learn (the SkillHive identity). */
export type BeeType = 'forager' | 'apprentice';

/** A border or badge from the shop, shown on the hexagon avatar. */
export interface EquippedView {
  itemId: string;
  name: string;
  imageUrl: string | null;
}

type EquippedSource = { item: Types.ObjectId; name: string; imagePath?: string | null } | null | undefined;

function toEquipped(e: EquippedSource): EquippedView | null {
  // Shop images are uploads like avatars ("shop/x.webp"); the admin app adds them in Phase 7.
  return e ? { itemId: String(e.item), name: e.name, imageUrl: avatarUrl(e.imagePath) } : null;
}

export interface TutorStats {
  headline?: string;
  skills: string[];
  categoryIds: string[];
  ratingAvg?: number;
  ratingCount: number;
  sessionsDone: number;
  /** People following this tutor (public, like the rating). */
  followerCount: number;
}

export interface PublicUser {
  id: string;
  username: string;
  fullName: string;
  initials: string;
  avatarUrl: string | null;
  roles: Role[];
  beeType: BeeType;
  level: number;
  equipped: { border: EquippedView | null; badge: EquippedView | null };
  college?: string;
  course?: string;
  yearLevel?: number;
  bio?: string;
  tutor?: TutorStats;
}

/** The fields toPublicUser reads, so callers can load just these. */
export type PublicUserSource = Pick<
  UserSource,
  '_id' | 'username' | 'fullName' | 'avatarPath' | 'roles' | 'level' | 'college' | 'course' | 'yearLevel' | 'bio' | 'tutorProfile'
> & { equipped?: { border?: EquippedSource; badge?: EquippedSource } | null };

/** What other users (and guests browsing tutors) may see: no student ID, email, wallet, points or GCash details. */
export function toPublicUser(user: PublicUserSource): PublicUser {
  const roles = user.roles.filter((r) => r === 'learner' || r === 'tutor');
  const isTutor = roles.includes('tutor');
  const tp = user.tutorProfile;
  return {
    id: String(user._id),
    username: user.username,
    fullName: user.fullName,
    initials: initialsOf(user.fullName),
    avatarUrl: avatarUrl(user.avatarPath),
    roles,
    beeType: isTutor ? 'forager' : 'apprentice',
    level: user.level,
    equipped: { border: toEquipped(user.equipped?.border), badge: toEquipped(user.equipped?.badge) },
    college: opt(user.college),
    course: opt(user.course),
    yearLevel: opt(user.yearLevel),
    bio: opt(user.bio),
    tutor: isTutor
      ? {
          headline: opt(tp?.headline),
          skills: tp?.skills ?? [],
          categoryIds: (tp?.categories ?? []).map(String),
          ratingAvg: opt(tp?.ratingAvg),
          ratingCount: tp?.ratingCount ?? 0,
          sessionsDone: tp?.sessionsDone ?? 0,
          followerCount: tp?.followerCount ?? 0,
        }
      : undefined,
  };
}

export interface SelfUser extends Omit<PublicUser, 'roles' | 'tutor'> {
  roles: Role[];
  studentId?: string;
  email?: string;
  status: string;
  mustChangePassword: boolean;
  wallet: { balance: number; cashable: number; cashoutHeld: number };
  points: number;
  pointsEarned: number;
  xp: number;
  sessionsAttended: number;
  referralCode?: string;
  tutor?: TutorStats & { gcash?: { number?: string; name?: string } };
  tutorApplication?: { status: string; submittedAt?: string; reviewedAt?: string; note?: string };
  createdAt?: string;
}

/** What the signed-in user sees about themself. Still no password hash or token version. */
export function toSelfUser(user: UserSource): SelfUser {
  const base = toPublicUser(user);
  const gcash = user.tutorProfile?.gcash;
  const app = user.tutorApplication;
  return {
    ...base,
    roles: user.roles,
    studentId: opt(user.studentId),
    email: opt(user.email),
    status: user.status,
    mustChangePassword: user.mustChangePassword,
    wallet: {
      balance: user.wallet?.balance ?? 0,
      cashable: user.wallet?.cashable ?? 0,
      cashoutHeld: user.wallet?.cashoutHeld ?? 0,
    },
    points: user.points,
    pointsEarned: user.pointsEarned ?? 0,
    xp: user.xp,
    sessionsAttended: user.sessionsAttended ?? 0,
    referralCode: opt(user.referral?.code),
    tutor: base.tutor
      ? { ...base.tutor, gcash: gcash?.number ? { number: gcash.number, name: opt(gcash.name) } : undefined }
      : undefined,
    tutorApplication: app?.status
      ? {
          status: app.status,
          submittedAt: app.submittedAt?.toISOString(),
          reviewedAt: app.review?.at?.toISOString(),
          // The reviewer's note is shown on a rejection, so the learner knows what to improve.
          note: app.status === 'rejected' ? opt(app.review?.note) : undefined,
        }
      : undefined,
    createdAt: user.createdAt?.toISOString(),
  };
}
