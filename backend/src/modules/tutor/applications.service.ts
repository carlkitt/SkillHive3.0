import { Types } from 'mongoose';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { withTransaction } from '../../db/connect.js';
import { badRequest, conflict, notFound } from '../../lib/errors.js';
import { objectIdSchema } from '../../http/validate.js';
import { Category } from '../../models/category.js';
import { User } from '../../models/user.js';
import { recordAudit } from '../audit/audit.service.js';
import type { ReviewContext } from '../registrations/registrations.service.js';
import { toSelfUser, type SelfUser } from '../users/presenter.js';
import { skillsSchema } from './rules.js';

const categoryIdsSchema = z
  .array(objectIdSchema)
  .min(1, 'Pick at least one category.')
  .max(3, 'Pick at most 3 categories.')
  .transform((ids) => [...new Map(ids.map((id) => [String(id), id])).values()]);

export const applyTutorSchema = z.object({
  headline: z.string().trim().min(10, 'Use at least 10 characters.').max(120),
  skills: skillsSchema,
  categoryIds: categoryIdsSchema,
  about: z.string().trim().min(30, 'Tell us a bit more (at least 30 characters).').max(1000),
});

export const tutorProfileSchema = z
  .object({
    headline: z.string().trim().min(10).max(120),
    skills: skillsSchema,
    categoryIds: categoryIdsSchema,
  })
  .partial()
  .strict();

async function assertActiveCategories(ids: Types.ObjectId[]): Promise<void> {
  const found = await Category.countDocuments({ _id: { $in: ids }, active: true });
  if (found !== ids.length) throw badRequest('invalid_category', 'Pick categories from the list.');
}

/** "Apply as tutor" for an existing learner (Forager Bee sign-ups are tutors from the start). */
export async function submitTutorApplication(
  deps: Deps,
  userId: string,
  input: z.infer<typeof applyTutorSchema>,
): Promise<SelfUser> {
  await assertActiveCategories(input.categoryIds);
  const user = await User.findOneAndUpdate(
    { _id: userId, status: 'active', roles: { $ne: 'tutor' }, 'tutorApplication.status': { $ne: 'pending' } },
    {
      $set: {
        tutorApplication: {
          status: 'pending',
          headline: input.headline,
          skills: input.skills,
          categories: input.categoryIds,
          about: input.about,
          submittedAt: deps.now(),
        },
      },
    },
    { returnDocument: 'after' },
  ).lean();
  if (!user) {
    const current = await User.findById(userId).select({ roles: 1 }).lean();
    if (current?.roles.includes('tutor')) throw conflict('already_tutor', 'You’re already a tutor.');
    throw conflict('application_pending', 'Your application is already waiting for review.');
  }
  deps.realtime.toAdmins('tutor_application:new', { userId });
  return toSelfUser(user);
}

/** Admin approval (routes in Phase 7): adds the tutor role and copies the application into the profile. */
export async function approveTutorApplication(
  deps: Deps,
  userId: string,
  review: ReviewContext & { note?: string },
): Promise<void> {
  await withTransaction(async (session) => {
    const user = await User.findOne({ _id: userId, 'tutorApplication.status': 'pending' }).session(session).lean();
    if (!user) throw notFound('No pending tutor application for this user.');
    const app = user.tutorApplication!;
    const now = deps.now();
    await User.updateOne(
      { _id: user._id, 'tutorApplication.status': 'pending' },
      {
        $addToSet: { roles: 'tutor' },
        $set: {
          'tutorApplication.status': 'approved',
          'tutorApplication.review': { by: new Types.ObjectId(review.adminId), at: now, note: review.note },
          'tutorProfile.headline': app.headline,
          'tutorProfile.skills': app.skills,
          'tutorProfile.categories': app.categories,
          'tutorProfile.approvedAt': now,
        },
      },
      { session },
    );
    await recordAudit(
      {
        actor: review.adminId,
        actorRoles: ['admin'],
        action: 'tutor_application.approved',
        target: { kind: 'user', id: user._id },
        ...review.meta,
      },
      session,
    );
  });
  deps.realtime.toUser(userId, 'tutor_application:updated', { status: 'approved' });
}

export async function rejectTutorApplication(
  deps: Deps,
  userId: string,
  review: ReviewContext & { note: string },
): Promise<void> {
  const note = review.note.trim();
  if (!note) throw badRequest('note_required', 'Tell the learner why, so they can improve and apply again.');
  await withTransaction(async (session) => {
    const res = await User.updateOne(
      { _id: userId, 'tutorApplication.status': 'pending' },
      {
        $set: {
          'tutorApplication.status': 'rejected',
          'tutorApplication.review': { by: new Types.ObjectId(review.adminId), at: deps.now(), note },
        },
      },
      { session },
    );
    if (res.matchedCount === 0) throw notFound('No pending tutor application for this user.');
    await recordAudit(
      {
        actor: review.adminId,
        actorRoles: ['admin'],
        action: 'tutor_application.rejected',
        target: { kind: 'user', id: userId },
        details: { note },
        ...review.meta,
      },
      session,
    );
  });
  deps.realtime.toUser(userId, 'tutor_application:updated', { status: 'rejected' });
}

/** A tutor edits the profile learners see: headline, skills and categories. */
export async function updateTutorProfile(userId: string, input: z.infer<typeof tutorProfileSchema>): Promise<SelfUser> {
  if (input.categoryIds) await assertActiveCategories(input.categoryIds);
  const set: Record<string, unknown> = {};
  if (input.headline !== undefined) set['tutorProfile.headline'] = input.headline;
  if (input.skills !== undefined) set['tutorProfile.skills'] = input.skills;
  if (input.categoryIds !== undefined) set['tutorProfile.categories'] = input.categoryIds;
  const user = await User.findOneAndUpdate({ _id: userId, roles: 'tutor' }, { $set: set }, { returnDocument: 'after' }).lean();
  if (!user) throw notFound('Tutor profile not found.');
  return toSelfUser(user);
}
