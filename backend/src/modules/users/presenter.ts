import type { Types } from 'mongoose';
import { initialsOf } from '../../lib/text.js';
import type { Role } from '../../models/common.js';
import type { UserDoc } from '../../models/user.js';

/**
 * The only two shapes a user ever leaves the API in. Both are built field by field, so a new
 * field on the model (or a stray password hash) is never sent unless it is added here.
 */

type UserSource = Omit<UserDoc, 'passwordHash'> & {
  _id: Types.ObjectId;
  createdAt?: Date | null;
};

const opt = <T>(value: T | null | undefined): T | undefined => value ?? undefined;

/** Stored "avatars/x.webp" → "/api/v1/files/avatars/x.webp"; clients prefix their API host. */
export function avatarUrl(stored: string | null | undefined): string | null {
  return stored ? `/api/v1/files/${stored}` : null;
}

export interface PublicUser {
  id: string;
  username: string;
  fullName: string;
  initials: string;
  avatarUrl: string | null;
  roles: Role[];
  level: number;
  college?: string;
  course?: string;
  yearLevel?: number;
  bio?: string;
  tutor?: {
    headline?: string;
    skills: string[];
    ratingAvg?: number;
    ratingCount: number;
    sessionsDone: number;
  };
}

/** What other users may see: no student ID, email, wallet, points or GCash details. */
export function toPublicUser(user: UserSource): PublicUser {
  const roles = user.roles.filter((r) => r === 'learner' || r === 'tutor');
  const tp = user.tutorProfile;
  return {
    id: String(user._id),
    username: user.username,
    fullName: user.fullName,
    initials: initialsOf(user.fullName),
    avatarUrl: avatarUrl(user.avatarPath),
    roles,
    level: user.level,
    college: opt(user.college),
    course: opt(user.course),
    yearLevel: opt(user.yearLevel),
    bio: opt(user.bio),
    tutor: roles.includes('tutor')
      ? {
          headline: opt(tp?.headline),
          skills: tp?.skills ?? [],
          ratingAvg: opt(tp?.ratingAvg),
          ratingCount: tp?.ratingCount ?? 0,
          sessionsDone: tp?.sessionsDone ?? 0,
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
  xp: number;
  referralCode?: string;
  tutor?: PublicUser['tutor'] & { gcash?: { number?: string; name?: string } };
  createdAt?: string;
}

/** What the signed-in user sees about themself. Still no password hash or token version. */
export function toSelfUser(user: UserSource): SelfUser {
  const base = toPublicUser(user);
  const gcash = user.tutorProfile?.gcash;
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
    xp: user.xp,
    referralCode: opt(user.referral?.code),
    tutor: base.tutor
      ? { ...base.tutor, gcash: gcash?.number ? { number: gcash.number, name: opt(gcash.name) } : undefined }
      : undefined,
    createdAt: user.createdAt?.toISOString(),
  };
}
