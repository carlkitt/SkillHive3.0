import { Types } from 'mongoose';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { badRequest, conflict, notFound } from '../../lib/errors.js';
import { objectIdSchema, pageSchema, toPage, type Page } from '../../http/validate.js';
import { MAX_SESSION_IMAGES, TutoringSession, type TutoringSessionDoc } from '../../models/tutoring-session.js';
import type { AdminContext } from '../admin/context.js';
import { recordAudit } from '../audit/audit.service.js';
import { toSessionImageView, type SessionImageView } from '../catalog/presenter.js';
import { notify } from '../notifications/notifications.service.js';

/**
 * Session pictures (FEED_PLAN §1.5, F8, F9): a tutor adds up to six to a session, which show on
 * its feed card, its page and (the first) in lists. They show as soon as they're uploaded; an
 * admin can remove one, with a reason the tutor is told.
 */

type SessionImage = TutoringSessionDoc['images'][number];

const tooMany = () =>
  conflict('too_many_images', `A session can have up to ${MAX_SESSION_IMAGES} pictures. Remove one to add another.`, {
    max: MAX_SESSION_IMAGES,
  });

async function ownSessionImages(tutorId: string, sessionId: Types.ObjectId): Promise<SessionImage[]> {
  const session = await TutoringSession.findOne({ _id: sessionId, tutor: tutorId }).select({ images: 1 }).lean();
  if (!session) throw notFound('Session not found.');
  return session.images ?? [];
}

export interface PicturesResult {
  images: SessionImageView[];
}

/**
 * Adds a picture at the end. The files are written first and taken away again if the session
 * refuses it; the limit is part of the update's filter, so two uploads at once can't pass it.
 */
export async function addSessionPicture(
  deps: Deps,
  tutorId: string,
  sessionId: Types.ObjectId,
  input: Buffer,
): Promise<PicturesResult & { image: SessionImageView }> {
  // Checked before the work of resizing too: the usual refusal is a seventh picture.
  if ((await ownSessionImages(tutorId, sessionId)).length >= MAX_SESSION_IMAGES) throw tooMany();

  const saved = await deps.storage.saveSessionPicture(input);
  const image = { _id: new Types.ObjectId(), ...saved, addedAt: deps.now() };
  const updated = await TutoringSession.findOneAndUpdate(
    { _id: sessionId, tutor: tutorId, [`images.${MAX_SESSION_IMAGES - 1}`]: { $exists: false } },
    { $push: { images: image } },
    { returnDocument: 'after', projection: { images: 1 } },
  ).lean();
  if (!updated) {
    await deps.storage.removeSessionPicture(saved.name);
    // Either the session went (another device deleted it?) or another upload took the last place.
    if (!(await TutoringSession.exists({ _id: sessionId, tutor: tutorId }))) throw notFound('Session not found.');
    throw tooMany();
  }
  return { images: updated.images.map(toSessionImageView), image: toSessionImageView(image as SessionImage) };
}

/** Takes a picture off its session, then deletes its files. Null when the session has no such picture. */
async function pullPicture(
  deps: Deps,
  filter: { _id: Types.ObjectId; tutor?: string },
  imageId: Types.ObjectId,
): Promise<{ removed: SessionImage; images: SessionImage[]; tutor: Types.ObjectId; title: string } | null> {
  const before = await TutoringSession.findOneAndUpdate(
    { ...filter, 'images._id': imageId },
    { $pull: { images: { _id: imageId } } },
    { returnDocument: 'before', projection: { images: 1, tutor: 1, title: 1 } },
  ).lean();
  if (!before) return null;
  const removed = before.images.find((i) => String(i._id) === String(imageId))!;
  await deps.storage.removeSessionPicture(removed.name);
  return { removed, images: before.images.filter((i) => i !== removed), tutor: before.tutor, title: before.title };
}

export async function removeSessionPicture(deps: Deps, tutorId: string, sessionId: Types.ObjectId, imageId: Types.ObjectId): Promise<PicturesResult> {
  const result = await pullPicture(deps, { _id: sessionId, tutor: tutorId }, imageId);
  if (!result) {
    await ownSessionImages(tutorId, sessionId); // 404 for someone else's session
    throw notFound('Picture not found.');
  }
  return { images: result.images.map(toSessionImageView) };
}

export const pictureOrderSchema = z.object({ ids: z.array(objectIdSchema).min(1).max(MAX_SESSION_IMAGES) }).strict();

/** Puts the pictures in this order; the first becomes the cover. The list must name each one once. */
export async function reorderSessionPictures(
  tutorId: string,
  sessionId: Types.ObjectId,
  input: z.infer<typeof pictureOrderSchema>,
): Promise<PicturesResult> {
  const current = await ownSessionImages(tutorId, sessionId);
  const byId = new Map(current.map((i) => [String(i._id), i]));
  const wanted = input.ids.map(String);
  if (wanted.length !== current.length || new Set(wanted).size !== wanted.length || !wanted.every((id) => byId.has(id))) {
    throw badRequest('order_mismatch', 'List every picture of this session once.');
  }
  const ordered = wanted.map((id) => byId.get(id)!);
  // Only if nothing was added or removed meanwhile: the same pictures, as many as before.
  const updated = await TutoringSession.findOneAndUpdate(
    { _id: sessionId, tutor: tutorId, images: { $size: current.length }, 'images._id': { $all: ordered.map((i) => i._id) } },
    { $set: { images: ordered } },
    { returnDocument: 'after', projection: { images: 1 } },
  ).lean();
  if (!updated) throw conflict('pictures_changed', 'The pictures changed meanwhile. Reload them and try again.');
  return { images: updated.images.map(toSessionImageView) };
}

// ---------------------------------------------------------------- admin (F9)

export const recentPicturesSchema = pageSchema;

export interface AdminPictureView extends SessionImageView {
  addedAt: string;
  session: { id: string; title: string; active: boolean };
  tutor: { id: string; fullName: string };
}

/** Every session picture, newest first, for the admin's Pictures page. */
export async function listRecentPictures(query: z.infer<typeof recentPicturesSchema>): Promise<Page<AdminPictureView>> {
  const rows = await TutoringSession.aggregate<{
    _id: Types.ObjectId;
    title: string;
    active: boolean;
    image: SessionImage;
    tutorDoc?: { _id: Types.ObjectId; fullName: string };
  }>([
    { $match: { 'images.0': { $exists: true } } },
    { $project: { title: 1, active: 1, tutor: 1, image: '$images' } },
    { $unwind: '$image' },
    { $sort: { 'image.addedAt': -1, 'image._id': -1 } },
    { $skip: (query.page - 1) * query.limit },
    { $limit: query.limit + 1 },
    { $lookup: { from: 'users', localField: 'tutor', foreignField: '_id', as: 'tutorDoc', pipeline: [{ $project: { fullName: 1 } }] } },
    { $addFields: { tutorDoc: { $first: '$tutorDoc' } } },
  ]);
  const page = toPage(rows, query);
  return {
    ...page,
    items: page.items.map((r) => ({
      ...toSessionImageView(r.image),
      addedAt: r.image.addedAt.toISOString(),
      session: { id: String(r._id), title: r.title, active: r.active },
      tutor: { id: String(r.tutorDoc?._id ?? ''), fullName: r.tutorDoc?.fullName ?? '' },
    })),
  };
}

export const removePictureSchema = z.object({ reason: z.string().trim().min(3, 'Say why, in a few words.').max(300) }).strict();

/** An admin removes a picture (F9): audited, and the tutor is told why. */
export async function removePictureAsAdmin(
  deps: Deps,
  sessionId: Types.ObjectId,
  imageId: Types.ObjectId,
  input: z.infer<typeof removePictureSchema>,
  ctx: AdminContext,
): Promise<PicturesResult> {
  const result = await pullPicture(deps, { _id: sessionId }, imageId);
  if (!result) throw notFound('Picture not found.');
  await recordAudit({
    actor: ctx.adminId,
    actorRoles: ['admin'],
    action: 'session.image_removed',
    target: { kind: 'session', id: sessionId },
    details: { imageId: String(imageId), reason: input.reason },
    ...ctx.meta,
  });
  await notify(deps, result.tutor, {
    type: 'session.image_removed',
    title: 'A picture was removed',
    body: `A picture was removed from ${result.title}: ${input.reason}`,
    data: { sessionId: String(sessionId) },
  });
  return { images: result.images.map(toSessionImageView) };
}
