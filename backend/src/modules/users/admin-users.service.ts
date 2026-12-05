import type { Types } from 'mongoose';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { withTransaction } from '../../db/connect.js';
import { duplicateKeyField } from '../../db/errors.js';
import { badRequest, conflict, forbidden, notFound } from '../../lib/errors.js';
import { escapeRegex, normalizeStudentId } from '../../lib/text.js';
import { pageSchema, toPage, type Page } from '../../http/validate.js';
import { Booking } from '../../models/booking.js';
import { Cashout } from '../../models/cashout.js';
import { Slot } from '../../models/slot.js';
import { User } from '../../models/user.js';
import type { AdminContext } from '../admin/context.js';
import { recordAudit } from '../audit/audit.service.js';
import { hashPassword, temporaryPassword } from '../auth/passwords.js';
import { revokeAllRefreshTokens } from '../auth/refresh-tokens.js';
import { refreshTutorSearchText } from '../tutor/sessions.service.js';
import { toPublicUser, toSelfUser, type PublicUser, type SelfUser, type UserSource } from './presenter.js';

/** The admin app's Users page: find, view, correct, deactivate, reset a password. */

export const adminUserListSchema = pageSchema.extend({
  /** Name, username, student ID or email. */
  q: z.string().trim().max(100).optional(),
  role: z.enum(['learner', 'tutor', 'admin']).optional(),
  status: z.enum(['active', 'deactivated']).optional(),
  college: z.string().trim().max(80).optional(),
  sort: z.enum(['newest', 'name', 'last_login']).default('newest'),
});

const emptyToNull = (v: unknown) => (typeof v === 'string' && v.trim() === '' ? null : v);

/** What an admin may correct. The rest (wallet, points, roles) has its own audited door. */
export const adminUpdateUserSchema = z
  .object({
    fullName: z.string().trim().min(3).max(100),
    studentId: z.preprocess(
      emptyToNull,
      z
        .string()
        .trim()
        .transform(normalizeStudentId)
        .pipe(z.string().regex(/^[A-Z0-9]{3,20}$/, 'Student IDs are 3 to 20 letters and digits.'))
        .nullable(),
    ),
    email: z.preprocess(emptyToNull, z.email('Enter a valid email address.').max(254).toLowerCase().nullable()),
    college: z.preprocess(emptyToNull, z.string().trim().max(80).nullable()),
    course: z.preprocess(emptyToNull, z.string().trim().max(40).nullable()),
    yearLevel: z.number().int().min(1).max(6).nullable(),
  })
  .partial()
  .strict();

export const userStatusSchema = z.object({
  status: z.enum(['active', 'deactivated']),
  reason: z.string().trim().min(5, 'Say why, in a few words.').max(300),
});

export interface AdminUserView extends SelfUser {
  lastLoginAt?: string;
  online: boolean;
}

function toAdminUserView(deps: Deps, u: UserSource): AdminUserView {
  return { ...toSelfUser(u), lastLoginAt: u.lastLoginAt?.toISOString(), online: deps.realtime.isOnline(String(u._id)) };
}

export async function listUsers(deps: Deps, query: z.infer<typeof adminUserListSchema>): Promise<Page<AdminUserView> & { total: number }> {
  const filter: Record<string, unknown> = { roles: { $ne: 'system' } };
  if (query.role) filter['roles'] = query.role;
  if (query.status) filter['status'] = query.status;
  if (query.college) filter['college'] = { $regex: `^${escapeRegex(query.college)}$`, $options: 'i' };
  if (query.q) {
    const text = { $regex: escapeRegex(query.q), $options: 'i' };
    filter['$or'] = [
      { fullName: text },
      { username: query.q.toLowerCase() },
      { studentId: normalizeStudentId(query.q) },
      { email: query.q.toLowerCase() },
    ];
  }
  const sort: Record<string, 1 | -1> =
    query.sort === 'name' ? { fullName: 1 } : query.sort === 'last_login' ? { lastLoginAt: -1 } : { createdAt: -1 };
  const [rows, total] = await Promise.all([
    User.find(filter)
      .sort({ ...sort, _id: 1 })
      .skip((query.page - 1) * query.limit)
      .limit(query.limit + 1)
      .lean(),
    User.countDocuments(filter),
  ]);
  return { ...toPage(rows.map((u) => toAdminUserView(deps, u)), query), total };
}

export interface AdminUserDetail extends AdminUserView {
  referredBy: PublicUser | null;
  registrationId?: string;
  stats: {
    bookings: number;
    upcomingBookings: number;
    upcomingSlots: number;
    pendingCashouts: number;
  };
}

export async function getAdminUser(deps: Deps, userId: Types.ObjectId): Promise<AdminUserDetail> {
  const user = await User.findById(userId).lean();
  if (!user || user.roles.includes('system')) throw notFound('User not found.');
  const now = deps.now();
  const [referrer, bookings, upcomingBookings, upcomingSlots, pendingCashouts] = await Promise.all([
    user.referral?.referredBy ? User.findById(user.referral.referredBy).lean() : null,
    Booking.countDocuments({ learner: userId }),
    Booking.countDocuments({ learner: userId, status: 'confirmed', startsAt: { $gte: now } }),
    Slot.countDocuments({ tutor: userId, status: { $in: ['scheduled', 'live'] }, endsAt: { $gte: now } }),
    Cashout.countDocuments({ tutor: userId, status: 'requested' }),
  ]);
  return {
    ...toAdminUserView(deps, user),
    referredBy: referrer ? toPublicUser(referrer) : null,
    registrationId: user.registration ? String(user.registration) : undefined,
    stats: { bookings, upcomingBookings, upcomingSlots, pendingCashouts },
  };
}

/** Corrects profile fields from the sign-up (a misspelt name, a wrong ID). Audited with before and after. */
export async function adminUpdateUser(
  deps: Deps,
  userId: Types.ObjectId,
  input: z.infer<typeof adminUpdateUserSchema>,
  ctx: AdminContext,
): Promise<AdminUserDetail> {
  const keys = Object.keys(input) as (keyof typeof input)[];
  if (keys.length === 0) throw badRequest('nothing_to_change', 'Change at least one field.');
  const set: Record<string, unknown> = {};
  const unset: Record<string, 1> = {};
  for (const key of keys) {
    const value = input[key];
    if (value === null) unset[key] = 1;
    else set[key] = value;
  }
  let before;
  try {
    before = await User.findOneAndUpdate(
      { _id: userId, roles: { $ne: 'system' } },
      { ...(Object.keys(set).length ? { $set: set } : {}), ...(Object.keys(unset).length ? { $unset: unset } : {}) },
      { runValidators: true },
    ).lean();
  } catch (err) {
    if (duplicateKeyField(err) === 'studentId') throw conflict('student_id_registered', 'Another account already has this student ID.');
    throw err;
  }
  if (!before) throw notFound('User not found.');

  if (input.fullName && input.fullName !== before.fullName && before.roles.includes('tutor')) {
    await refreshTutorSearchText(userId);
  }
  await recordAudit({
    actor: ctx.adminId,
    actorRoles: ['admin'],
    action: 'user.updated',
    target: { kind: 'user', id: userId },
    details: { before: Object.fromEntries(keys.map((k) => [k, before[k] ?? null])), after: input },
    ...ctx.meta,
  });
  return getAdminUser(deps, userId);
}

/** Signs a user out everywhere at once: old access tokens stop working and sockets drop. */
async function signOutEverywhere(deps: Deps, userId: Types.ObjectId, reason: string): Promise<void> {
  await revokeAllRefreshTokens(deps, userId, reason);
  deps.realtime.disconnectUser(String(userId));
}

/**
 * Deactivates (signs out everywhere and blocks login) or reactivates an account. An admin can't
 * deactivate themself or the last active admin. A deactivated tutor's booked slots are left to
 * the Q2 rule: never started, so every learner is refunded.
 */
export async function setUserStatus(
  deps: Deps,
  userId: Types.ObjectId,
  input: z.infer<typeof userStatusSchema>,
  ctx: AdminContext,
): Promise<AdminUserDetail> {
  if (String(userId) === ctx.adminId) throw forbidden("You can't change your own account's status.");
  await withTransaction(async (session) => {
    const user = await User.findOne({ _id: userId, roles: { $ne: 'system' } }).session(session).lean();
    if (!user) throw notFound('User not found.');
    if (user.status === input.status) return;
    if (input.status === 'deactivated' && user.roles.includes('admin')) {
      const otherAdmins = await User.countDocuments({ _id: { $ne: userId }, roles: 'admin', status: 'active' }).session(session);
      if (otherAdmins === 0) throw conflict('last_admin', "The last active admin can't be deactivated.");
    }
    await User.updateOne(
      { _id: userId },
      { $set: { status: input.status }, ...(input.status === 'deactivated' ? { $inc: { tokenVersion: 1 } } : {}) },
      { session },
    );
    await recordAudit(
      {
        actor: ctx.adminId,
        actorRoles: ['admin'],
        action: input.status === 'deactivated' ? 'user.deactivated' : 'user.reactivated',
        target: { kind: 'user', id: userId },
        details: { reason: input.reason },
        ...ctx.meta,
      },
      session,
    );
  });
  if (input.status === 'deactivated') await signOutEverywhere(deps, userId, 'deactivated');
  return getAdminUser(deps, userId);
}

/**
 * Gives a student or tutor a one-time password (shown once, never stored in plain text) and
 * signs them out everywhere; they must choose a new one at their next login. Admin passwords
 * are reset with the create-admin script on the server instead.
 */
export async function resetUserPassword(deps: Deps, userId: Types.ObjectId, ctx: AdminContext): Promise<{ temporaryPassword: string }> {
  const user = await User.findById(userId).select({ roles: 1 }).lean();
  if (!user || user.roles.includes('system')) throw notFound('User not found.');
  if (user.roles.includes('admin')) {
    throw forbidden('Admin passwords are reset on the server with: npm run create-admin -- --username <name> --reset');
  }
  const password = temporaryPassword();
  const passwordHash = await hashPassword(password, deps.config.auth.bcryptRounds);
  await User.updateOne({ _id: userId }, { $set: { passwordHash, mustChangePassword: true }, $inc: { tokenVersion: 1 } });
  await signOutEverywhere(deps, userId, 'admin_reset');
  await recordAudit({
    actor: ctx.adminId,
    actorRoles: ['admin'],
    action: 'user.password_reset',
    target: { kind: 'user', id: userId },
    ...ctx.meta,
  });
  return { temporaryPassword: password };
}
