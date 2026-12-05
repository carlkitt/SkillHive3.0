import { Types, type ClientSession } from 'mongoose';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { withTransaction } from '../../db/connect.js';
import { duplicateKeyField } from '../../db/errors.js';
import { badRequest, conflict, notFound } from '../../lib/errors.js';
import { randomCode } from '../../lib/crypto.js';
import { normalizeStudentId } from '../../lib/text.js';
import { ReconciliationLog } from '../../models/reconciliation-log.js';
import { Registration } from '../../models/registration.js';
import { RosterStudent } from '../../models/roster-student.js';
import { User } from '../../models/user.js';
import { recordAudit } from '../audit/audit.service.js';
import { hashPassword, passwordSchema, usernameSchema } from '../auth/passwords.js';
import type { ClientMeta } from '../auth/refresh-tokens.js';
import { IMAGE_PRESETS } from '../files/storage.js';
import { track } from '../gamification/missions.service.js';
import { changePoints } from '../gamification/points.service.js';
import { notify } from '../notifications/notifications.service.js';
import { findRosterMatches } from './matching.js';

const emptyToUndefined = (v: unknown) => (typeof v === 'string' && v.trim() === '' ? undefined : v);

export const studentIdSchema = z
  .string()
  .trim()
  .transform(normalizeStudentId)
  .pipe(z.string().regex(/^[A-Z0-9]{3,20}$/, 'Enter your student ID as printed on your school ID.'));

/** The sign-up form. It arrives as multipart (for the ID photo), so every field is a string. */
export const registerSchema = z.object({
  studentId: studentIdSchema,
  fullName: z.string().trim().min(3, 'Enter your full name.').max(100),
  course: z.string().trim().min(2, 'Enter your course.').max(40),
  yearLevel: z.coerce.number().int().min(1).max(6),
  college: z.string().trim().min(2, 'Enter your college.').max(80),
  email: z.preprocess(emptyToUndefined, z.email('Enter a valid email address.').max(254).toLowerCase().optional()),
  wantsToTutor: z.preprocess(emptyToUndefined, z.stringbool().optional()),
  username: usernameSchema,
  password: passwordSchema,
  referralCode: z.preprocess(emptyToUndefined, z.string().trim().toUpperCase().max(20).optional()),
});
export type RegisterInput = z.infer<typeof registerSchema>;

const usernameTaken = () => conflict('username_taken', 'That username is taken. Please choose another.');
const studentIdRegistered = () =>
  conflict('student_id_registered', 'This student ID already has an account. Log in instead, or contact support.');
const alreadyPending = () =>
  conflict('registration_pending', 'A sign-up with this student ID is already waiting for review.');

/** Stores a sign-up for admin review, with its roster matches worked out up front. */
export async function submitRegistration(
  deps: Deps,
  input: RegisterInput,
  idPhoto: Buffer | undefined,
): Promise<{ id: string; status: 'pending'; submittedAt: string }> {
  const [userWithName, userWithId, pendingWithId, pendingWithName] = await Promise.all([
    User.exists({ username: input.username }),
    User.exists({ studentId: input.studentId }),
    Registration.exists({ studentId: input.studentId, status: 'pending' }),
    Registration.exists({ username: input.username, status: 'pending' }),
  ]);
  if (userWithName || pendingWithName) throw usernameTaken();
  if (userWithId) throw studentIdRegistered();
  if (pendingWithId) throw alreadyPending();
  if (input.referralCode && !(await User.exists({ 'referral.code': input.referralCode, status: 'active' }))) {
    throw badRequest('invalid_referral_code', "That referral code doesn't exist. Check it, or leave it empty.");
  }

  const [passwordHash, { matches, bestScore }] = await Promise.all([
    hashPassword(input.password, deps.config.auth.bcryptRounds),
    findRosterMatches(input),
  ]);
  const idPhotoPath = idPhoto ? await deps.storage.saveImage(idPhoto, IMAGE_PRESETS.idPhoto) : undefined;

  try {
    const { password, ...fields } = input;
    const [registration] = await Registration.create([
      { ...fields, passwordHash, idPhotoPath, rosterMatches: matches, bestScore, status: 'pending' },
    ]);
    deps.realtime.toAdmins('registration:new', { id: String(registration!._id), bestScore });
    return { id: String(registration!._id), status: 'pending', submittedAt: registration!.createdAt.toISOString() };
  } catch (err) {
    await deps.storage.remove(idPhotoPath);
    // Two sign-ups racing past the checks above: the unique indexes decide.
    const field = duplicateKeyField(err);
    if (field === 'username') throw usernameTaken();
    if (field === 'studentId') throw alreadyPending();
    throw err;
  }
}

/** "Check sign-up status" on the login screen. Both values must match, so IDs can't be probed alone. */
export const statusSchema = z.object({
  username: z.string().trim().toLowerCase().min(1).max(60),
  studentId: studentIdSchema,
});

export async function registrationStatus(input: z.infer<typeof statusSchema>) {
  const reg = await Registration.findOne({ username: input.username, studentId: input.studentId })
    .sort({ createdAt: -1 })
    .lean();
  if (!reg) throw notFound('No sign-up found with that username and student ID.');
  return {
    status: reg.status,
    submittedAt: reg.createdAt.toISOString(),
    reviewedAt: reg.review?.at?.toISOString(),
    // Only a rejection's note is shown to the applicant, so they know what to fix.
    note: reg.status === 'rejected' ? (reg.review?.note ?? undefined) : undefined,
  };
}

export interface ReviewContext {
  adminId: string;
  meta: ClientMeta;
}

async function uniqueReferralCode(session: ClientSession): Promise<string> {
  for (let attempt = 0; attempt < 10; attempt++) {
    const code = randomCode(8);
    if (!(await User.exists({ 'referral.code': code }).session(session))) return code;
  }
  throw new Error('Could not generate a unique referral code');
}

/**
 * Turns a pending sign-up into an account, inside the caller's transaction (bulk approval in
 * Phase 7 runs several in one). Every account can learn; a Forager Bee sign-up (`wantsToTutor`)
 * is a tutor from the start, as in v1: the admin saw that choice while reviewing.
 */
export async function approveInSession(
  deps: Deps,
  session: ClientSession,
  registrationId: string | Types.ObjectId,
  review: ReviewContext & { rosterId?: string; note?: string; batchId?: Types.ObjectId },
): Promise<{ userId: Types.ObjectId; referrerId?: Types.ObjectId }> {
  const reg = await Registration.findById(registrationId).select('+passwordHash').session(session);
  if (!reg) throw notFound('Sign-up not found.');
  if (reg.status !== 'pending') throw conflict('registration_not_pending', 'This sign-up was already reviewed.');

  // An entry the admin linked by hand ("Link other entry") counts unless another is picked now.
  const rosterId = review.rosterId ?? reg.linkedRoster ?? undefined;
  const roster = rosterId ? await RosterStudent.findById(rosterId).session(session).lean() : null;
  if (review.rosterId && !roster) throw notFound('Roster entry not found.');

  const referrer = reg.referralCode
    ? await User.findOne({ 'referral.code': reg.referralCode }).select({ _id: 1 }).session(session).lean()
    : null;

  const now = deps.now();
  let userId: Types.ObjectId;
  try {
    const [user] = await User.create(
      [
        {
          username: reg.username,
          passwordHash: reg.passwordHash,
          studentId: reg.studentId,
          fullName: reg.fullName,
          email: reg.email,
          college: reg.college,
          course: reg.course,
          yearLevel: reg.yearLevel,
          roles: reg.wantsToTutor ? ['learner', 'tutor'] : ['learner'],
          ...(reg.wantsToTutor ? { tutorProfile: { approvedAt: now } } : {}),
          referral: { code: await uniqueReferralCode(session), referredBy: referrer?._id },
          registration: reg._id,
        },
      ],
      { session },
    );
    userId = user!._id;
  } catch (err) {
    const field = duplicateKeyField(err);
    if (field === 'username') throw usernameTaken();
    if (field === 'studentId') throw studentIdRegistered();
    throw err;
  }

  reg.status = 'approved';
  reg.review = { by: new Types.ObjectId(review.adminId), at: now, note: review.note };
  reg.user = userId;
  if (roster) reg.linkedRoster = roster._id;
  if (review.batchId) reg.batch = review.batchId;
  await reg.save({ session });

  await ReconciliationLog.create(
    [
      {
        registration: reg._id,
        roster: roster?._id ?? reg.rosterMatches[0]?.roster,
        admin: review.adminId,
        action: 'approved',
        score: reg.bestScore,
        note: review.note,
      },
    ],
    { session },
  );
  await recordAudit(
    {
      actor: review.adminId,
      actorRoles: ['admin'],
      action: 'registration.approved',
      target: { kind: 'registration', id: reg._id },
      details: {
        userId: String(userId),
        username: reg.username,
        bestScore: reg.bestScore,
        tutor: reg.wantsToTutor,
        ...(review.batchId ? { batchId: String(review.batchId) } : {}),
      },
      ...review.meta,
    },
    session,
  );

  // Q6: the referral is recorded on the account; the reward is a setting (0 points by default).
  const reward = deps.config.business.referralRewardPoints;
  if (referrer && reward > 0) {
    await changePoints(session, {
      userId: referrer._id,
      delta: reward,
      reason: 'referral',
      key: `referral:${String(userId)}`,
      ref: { kind: 'user', id: userId },
      note: `${reg.fullName} joined with your code`,
    });
  }
  return { userId, referrerId: referrer?._id };
}

export async function approveRegistration(
  deps: Deps,
  registrationId: string,
  review: ReviewContext & { rosterId?: string; note?: string },
): Promise<{ userId: Types.ObjectId }> {
  const result = await withTransaction((session) => approveInSession(deps, session, registrationId, review));
  await afterApproval(deps, [result]);
  return { userId: result.userId };
}

/**
 * After approvals commit: the referrer's "Refer a friend" mission and a note that their friend
 * joined (with the points, if REFERRAL_REWARD_POINTS is set). Phase 7's bulk approval calls it too.
 */
export async function afterApproval(deps: Deps, approved: { userId: Types.ObjectId; referrerId?: Types.ObjectId }[]): Promise<void> {
  const reward = deps.config.business.referralRewardPoints;
  for (const { userId, referrerId } of approved) {
    if (!referrerId) continue;
    const friend = await User.findById(userId).select({ fullName: 1 }).lean();
    await notify(deps, referrerId, {
      type: 'referral.joined',
      title: 'Your friend joined SkillHive',
      body: `${friend?.fullName ?? 'Someone'} signed up with your referral code.${reward > 0 ? ` +${reward} points for you.` : ''}`,
      data: { userId: String(userId) },
    });
    await track(deps, referrerId, 'friend_referred');
  }
}

export async function rejectRegistration(
  deps: Deps,
  registrationId: string,
  review: ReviewContext & { note: string },
): Promise<void> {
  const note = review.note.trim();
  if (!note) throw badRequest('note_required', 'Tell the student why, so they can fix it and sign up again.');
  await withTransaction(async (session) => {
    const reg = await Registration.findOneAndUpdate(
      { _id: registrationId, status: 'pending' },
      { $set: { status: 'rejected', review: { by: review.adminId, at: deps.now(), note } } },
      { returnDocument: 'after', session },
    ).lean();
    if (!reg) {
      const exists = await Registration.exists({ _id: registrationId }).session(session);
      if (!exists) throw notFound('Sign-up not found.');
      throw conflict('registration_not_pending', 'This sign-up was already reviewed.');
    }
    await ReconciliationLog.create(
      [{ registration: reg._id, admin: review.adminId, action: 'rejected', score: reg.bestScore, note }],
      { session },
    );
    await recordAudit(
      {
        actor: review.adminId,
        actorRoles: ['admin'],
        action: 'registration.rejected',
        target: { kind: 'registration', id: reg._id },
        details: { username: reg.username, note },
        ...review.meta,
      },
      session,
    );
  });
}
