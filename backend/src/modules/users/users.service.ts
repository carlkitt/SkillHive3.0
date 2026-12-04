import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { notFound } from '../../lib/errors.js';
import { escapeRegex, normalizeStudentId } from '../../lib/text.js';
import { User } from '../../models/user.js';
import { IMAGE_PRESETS } from '../files/storage.js';
import { toPublicUser, toSelfUser, type PublicUser, type SelfUser } from './presenter.js';

export async function getSelf(userId: string): Promise<SelfUser> {
  const user = await User.findById(userId).lean();
  if (!user) throw notFound('Account not found.');
  return toSelfUser(user);
}

/**
 * Name, student ID, course, year and college come from the verified sign-up, so only an admin
 * changes them. `null` clears a field.
 */
export const updateSelfSchema = z
  .object({
    email: z.email('Enter a valid email address.').max(254).toLowerCase().nullable(),
    bio: z.string().trim().max(500).nullable(),
  })
  .partial()
  .strict();

export async function updateSelf(userId: string, input: z.infer<typeof updateSelfSchema>): Promise<SelfUser> {
  const set: Record<string, unknown> = {};
  const unset: Record<string, 1> = {};
  for (const [key, value] of Object.entries(input)) {
    if (value === undefined) continue;
    if (value === null || value === '') unset[key] = 1;
    else set[key] = value;
  }
  const user = await User.findByIdAndUpdate(
    userId,
    { ...(Object.keys(set).length ? { $set: set } : {}), ...(Object.keys(unset).length ? { $unset: unset } : {}) },
    { returnDocument: 'after', runValidators: true },
  ).lean();
  if (!user) throw notFound('Account not found.');
  return toSelfUser(user);
}

/** Saves a new profile photo (square, 512 px, metadata stripped) and deletes the old one. */
export async function setAvatar(deps: Deps, userId: string, image: Buffer): Promise<SelfUser> {
  const stored = await deps.storage.saveImage(image, IMAGE_PRESETS.avatar);
  const before = await User.findByIdAndUpdate(userId, { $set: { avatarPath: stored } }).select({ avatarPath: 1 }).lean();
  if (!before) {
    await deps.storage.remove(stored);
    throw notFound('Account not found.');
  }
  await deps.storage.remove(before.avatarPath);
  return getSelf(userId);
}

export const lookupSchema = z.object({ q: z.string().trim().min(2, 'Type at least 2 characters.').max(100) });

/**
 * "Add friend": exact username or student ID, or part of a name. Returns public fields only,
 * and never staff or system accounts.
 */
export async function lookupUsers(viewerId: string, q: string): Promise<PublicUser[]> {
  const username = q.toLowerCase();
  const studentId = normalizeStudentId(q);
  const users = await User.find({
    _id: { $ne: viewerId },
    status: 'active',
    roles: { $nin: ['admin', 'system'] },
    $or: [{ username }, { studentId }, { fullName: { $regex: escapeRegex(q), $options: 'i' } }],
  })
    .sort({ fullName: 1 })
    .limit(20)
    .lean();
  // Exact username / ID hits first.
  const exact = (u: (typeof users)[number]) => u.username === username || u.studentId === studentId;
  return users.sort((a, b) => Number(exact(b)) - Number(exact(a))).map(toPublicUser);
}
