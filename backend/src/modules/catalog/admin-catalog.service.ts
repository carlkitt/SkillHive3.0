import type { Types } from 'mongoose';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { duplicateKeyField } from '../../db/errors.js';
import { badRequest, conflict, notFound } from '../../lib/errors.js';
import { normalizeName } from '../../lib/text.js';
import { objectIdSchema } from '../../http/validate.js';
import { Category, type CategoryDoc } from '../../models/category.js';
import { FeaturedTutor, type FeaturedTutorDoc } from '../../models/featured-tutor.js';
import { TutoringSession } from '../../models/tutoring-session.js';
import { User } from '../../models/user.js';
import type { AdminContext } from '../admin/context.js';
import { recordAudit } from '../audit/audit.service.js';
import { toPublicUser, type PublicUser } from '../users/presenter.js';
import { TUTOR_PUBLIC_FIELDS, toCategoryView, type CategoryView } from './presenter.js';

/** The admin Catalog page: categories (the honeycomb) and featured tutors. */

const slugSchema = z
  .string()
  .trim()
  .toLowerCase()
  .regex(/^[a-z0-9]+(?:-[a-z0-9]+)*$/, 'Use lower-case letters, digits and dashes, e.g. "web-development".')
  .max(60);

const categoryFields = {
  name: z.string().trim().min(2).max(60),
  slug: slugSchema,
  description: z.string().trim().max(300),
  icon: z.string().trim().min(1).max(40),
  color: z.string().trim().regex(/^#[0-9A-Fa-f]{6}$/, 'Use a colour like #F7A21B.'),
  sortOrder: z.number().int().min(0).max(10_000),
  active: z.boolean(),
};
export const createCategorySchema = z
  .object(categoryFields)
  .partial({ slug: true, description: true, icon: true, color: true, sortOrder: true, active: true })
  .strict();
export const updateCategorySchema = z.object(categoryFields).partial().strict();

export interface AdminCategoryView extends CategoryView {
  sortOrder: number;
  active: boolean;
  /** Active sessions filed under it. */
  sessionCount: number;
  featuredCount: number;
}

const toSlug = (name: string) => normalizeName(name).replace(/\s+/g, '-').slice(0, 60) || 'category';

async function categoryViews(categories: CategoryDoc[]): Promise<AdminCategoryView[]> {
  const ids = categories.map((c) => c._id);
  const [sessions, featured] = await Promise.all([
    TutoringSession.aggregate<{ _id: Types.ObjectId; n: number }>([
      { $match: { active: true, category: { $in: ids } } },
      { $group: { _id: '$category', n: { $sum: 1 } } },
    ]),
    FeaturedTutor.aggregate<{ _id: Types.ObjectId; n: number }>([
      { $match: { active: true, category: { $in: ids } } },
      { $group: { _id: '$category', n: { $sum: 1 } } },
    ]),
  ]);
  const count = (rows: { _id: Types.ObjectId; n: number }[]) => new Map(rows.map((r) => [String(r._id), r.n]));
  const sessionCounts = count(sessions);
  const featuredCounts = count(featured);
  return categories.map((c) => ({
    ...toCategoryView(c),
    sortOrder: c.sortOrder ?? 0,
    active: c.active ?? true,
    sessionCount: sessionCounts.get(String(c._id)) ?? 0,
    featuredCount: featuredCounts.get(String(c._id)) ?? 0,
  }));
}

/** Every category, hidden ones too. */
export async function listAdminCategories(): Promise<AdminCategoryView[]> {
  return categoryViews(await Category.find().sort({ sortOrder: 1, name: 1 }).lean());
}

const slugTaken = () => conflict('slug_taken', 'Another category already uses this slug.');

export async function createCategory(input: z.infer<typeof createCategorySchema>, ctx: AdminContext): Promise<AdminCategoryView> {
  const sortOrder = input.sortOrder ?? ((await Category.findOne().sort({ sortOrder: -1 }).select({ sortOrder: 1 }).lean())?.sortOrder ?? 0) + 1;
  let created;
  try {
    [created] = await Category.create([{ ...input, slug: input.slug ?? toSlug(input.name), sortOrder }]);
  } catch (err) {
    if (duplicateKeyField(err) === 'slug') throw slugTaken();
    throw err;
  }
  if (!created) throw new Error('Nothing was created');
  await recordAudit({
    actor: ctx.adminId,
    actorRoles: ['admin'],
    action: 'category.created',
    target: { kind: 'category', id: created._id },
    details: { name: created.name, slug: created.slug },
    ...ctx.meta,
  });
  return (await categoryViews([created.toObject()]))[0]!;
}

/** Edits a category. Hiding one (active: false) takes it off the honeycomb; its sessions stay bookable from search. */
export async function updateCategory(id: Types.ObjectId, input: z.infer<typeof updateCategorySchema>, ctx: AdminContext): Promise<AdminCategoryView> {
  if (Object.keys(input).length === 0) throw badRequest('nothing_to_change', 'Change at least one field.');
  let updated;
  try {
    updated = await Category.findByIdAndUpdate(id, { $set: input }, { returnDocument: 'after', runValidators: true }).lean();
  } catch (err) {
    if (duplicateKeyField(err) === 'slug') throw slugTaken();
    throw err;
  }
  if (!updated) throw notFound('Category not found.');
  await recordAudit({
    actor: ctx.adminId,
    actorRoles: ['admin'],
    action: 'category.updated',
    target: { kind: 'category', id },
    details: { changes: input },
    ...ctx.meta,
  });
  return (await categoryViews([updated]))[0]!;
}

// ---------------------------------------------------------------------------------------------
// Featured tutors

const optionalDate = z.preprocess((v) => (v === '' ? null : v), z.coerce.date().nullable().optional());

export const featuredListSchema = z.object({ categoryId: objectIdSchema.optional() });
export const createFeaturedSchema = z
  .object({
    categoryId: objectIdSchema,
    tutorId: objectIdSchema,
    sortOrder: z.number().int().min(0).max(10_000).optional(),
    active: z.boolean().optional(),
    startsAt: optionalDate,
    endsAt: optionalDate,
  })
  .strict();
export const updateFeaturedSchema = createFeaturedSchema.omit({ categoryId: true, tutorId: true }).partial().strict();

export interface FeaturedView {
  id: string;
  categoryId: string;
  categoryName: string;
  tutor: PublicUser | null;
  sortOrder: number;
  active: boolean;
  startsAt?: string;
  endsAt?: string;
  /** Shown to students right now (active, within its dates, tutor still active). */
  showing: boolean;
}

async function featuredViews(deps: Deps, rows: FeaturedTutorDoc[]): Promise<FeaturedView[]> {
  const [tutors, categories] = await Promise.all([
    User.find({ _id: { $in: rows.map((r) => r.tutor) } }).select({ ...TUTOR_PUBLIC_FIELDS, status: 1 }).lean(),
    Category.find({ _id: { $in: rows.map((r) => r.category) } }).select({ name: 1 }).lean(),
  ]);
  const tutorById = new Map(tutors.map((t) => [String(t._id), t]));
  const nameById = new Map(categories.map((c) => [String(c._id), c.name]));
  const now = deps.now();
  return rows.map((r) => {
    const tutor = tutorById.get(String(r.tutor));
    const tutorOk = Boolean(tutor && tutor.status === 'active' && tutor.roles.includes('tutor'));
    const inWindow = (!r.startsAt || r.startsAt <= now) && (!r.endsAt || r.endsAt > now);
    return {
      id: String(r._id),
      categoryId: String(r.category),
      categoryName: nameById.get(String(r.category)) ?? 'Removed category',
      tutor: tutor ? toPublicUser(tutor) : null,
      sortOrder: r.sortOrder ?? 0,
      active: r.active ?? true,
      startsAt: r.startsAt?.toISOString(),
      endsAt: r.endsAt?.toISOString(),
      showing: Boolean(r.active) && inWindow && tutorOk,
    };
  });
}

export async function listFeatured(deps: Deps, query: z.infer<typeof featuredListSchema>): Promise<FeaturedView[]> {
  const rows = await FeaturedTutor.find(query.categoryId ? { category: query.categoryId } : {})
    .sort({ category: 1, sortOrder: 1, createdAt: 1 })
    .lean();
  return featuredViews(deps, rows);
}

function checkWindow(startsAt: Date | null | undefined, endsAt: Date | null | undefined): void {
  if (startsAt && endsAt && endsAt <= startsAt) throw badRequest('invalid_window', 'The end must be after the start.');
}

export async function createFeatured(deps: Deps, input: z.infer<typeof createFeaturedSchema>, ctx: AdminContext): Promise<FeaturedView> {
  checkWindow(input.startsAt, input.endsAt);
  const [category, tutor] = await Promise.all([
    Category.exists({ _id: input.categoryId }),
    User.exists({ _id: input.tutorId, roles: 'tutor', status: 'active' }),
  ]);
  if (!category) throw notFound('Category not found.');
  if (!tutor) throw badRequest('not_a_tutor', 'Pick an active tutor.');
  let created;
  try {
    [created] = await FeaturedTutor.create([
      {
        category: input.categoryId,
        tutor: input.tutorId,
        sortOrder: input.sortOrder ?? 0,
        active: input.active ?? true,
        startsAt: input.startsAt ?? undefined,
        endsAt: input.endsAt ?? undefined,
      },
    ]);
  } catch (err) {
    if (duplicateKeyField(err) === 'category') throw conflict('already_featured', 'This tutor is already featured in this category.');
    throw err;
  }
  if (!created) throw new Error('Nothing was created');
  await recordAudit({
    actor: ctx.adminId,
    actorRoles: ['admin'],
    action: 'featured.created',
    target: { kind: 'featuredTutor', id: created._id },
    details: { categoryId: String(input.categoryId), tutorId: String(input.tutorId) },
    ...ctx.meta,
  });
  return (await featuredViews(deps, [created.toObject()]))[0]!;
}

export async function updateFeatured(
  deps: Deps,
  id: Types.ObjectId,
  input: z.infer<typeof updateFeaturedSchema>,
  ctx: AdminContext,
): Promise<FeaturedView> {
  if (Object.keys(input).length === 0) throw badRequest('nothing_to_change', 'Change at least one field.');
  const current = await FeaturedTutor.findById(id).lean();
  if (!current) throw notFound('Featured tutor not found.');
  const startsAt = input.startsAt === undefined ? current.startsAt : input.startsAt;
  const endsAt = input.endsAt === undefined ? current.endsAt : input.endsAt;
  checkWindow(startsAt, endsAt);
  const set: Record<string, unknown> = {};
  const unset: Record<string, 1> = {};
  for (const [key, value] of Object.entries(input)) {
    if (value === null) unset[key] = 1;
    else if (value !== undefined) set[key] = value;
  }
  const updated = await FeaturedTutor.findByIdAndUpdate(
    id,
    { ...(Object.keys(set).length ? { $set: set } : {}), ...(Object.keys(unset).length ? { $unset: unset } : {}) },
    { returnDocument: 'after' },
  ).lean();
  await recordAudit({
    actor: ctx.adminId,
    actorRoles: ['admin'],
    action: 'featured.updated',
    target: { kind: 'featuredTutor', id },
    details: { changes: input },
    ...ctx.meta,
  });
  return (await featuredViews(deps, [updated!]))[0]!;
}

export async function deleteFeatured(id: Types.ObjectId, ctx: AdminContext): Promise<void> {
  const removed = await FeaturedTutor.findByIdAndDelete(id).lean();
  if (!removed) throw notFound('Featured tutor not found.');
  await recordAudit({
    actor: ctx.adminId,
    actorRoles: ['admin'],
    action: 'featured.removed',
    target: { kind: 'featuredTutor', id },
    details: { categoryId: String(removed.category), tutorId: String(removed.tutor) },
    ...ctx.meta,
  });
}
