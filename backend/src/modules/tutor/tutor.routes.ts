import type { Deps } from '../../deps.js';
import { badRequest } from '../../lib/errors.js';
import type { Routes } from '../../http/routes.js';
import { singleImage } from '../../http/upload.js';
import { authOf, idParam, parse } from '../../http/validate.js';
import { addSessionPicture, pictureOrderSchema, removeSessionPicture, reorderSessionPictures } from '../pictures/pictures.service.js';
import { applyTutorSchema, submitTutorApplication, tutorProfileSchema, updateTutorProfile } from './applications.service.js';
import { createSession, createSessionSchema, listOwnSessions, updateSession, updateSessionSchema } from './sessions.service.js';
import { toSlotView } from '../catalog/presenter.js';
import { cancelSlotWithRefunds } from '../bookings/bookings.service.js';
import {
  cancelSlotSchema,
  createSlots,
  createSlotsSchema,
  getSeatLimit,
  listOwnSlots,
  ownSlotsSchema,
  updateSlot,
  updateSlotSchema,
} from './slots.service.js';
import { RULES } from './rules.js';

/**
 * Tutor tools (public listener). Everything under /tutor needs the tutor role and only ever
 * touches the caller's own sessions and slots: another tutor's IDs answer 404.
 */
export function registerTutorRoutes(deps: Deps, routes: Routes): void {
  const tutorOnly = { access: 'roles', roles: ['tutor'] } as const;

  routes.add({ method: 'post', path: '/me/apply-tutor', access: 'user' }, async (req, res) => {
    const input = parse(applyTutorSchema, req.body ?? {});
    res.status(201).json({ user: await submitTutorApplication(deps, authOf(req).userId, input) });
  });

  routes.add({ method: 'patch', path: '/tutor/profile', ...tutorOnly }, async (req, res) => {
    res.json({ user: await updateTutorProfile(authOf(req).userId, parse(tutorProfileSchema, req.body ?? {})) });
  });

  routes.add({ method: 'get', path: '/tutor/sessions', ...tutorOnly }, async (req, res) => {
    res.json({ sessions: await listOwnSessions(deps, authOf(req).userId) });
  });

  routes.add({ method: 'post', path: '/tutor/sessions', ...tutorOnly }, async (req, res) => {
    const input = parse(createSessionSchema, req.body ?? {});
    res.status(201).json({ session: await createSession(deps, authOf(req).userId, input) });
  });

  routes.add({ method: 'patch', path: '/tutor/sessions/:id', ...tutorOnly }, async (req, res) => {
    const input = parse(updateSessionSchema, req.body ?? {});
    res.json({ session: await updateSession(deps, authOf(req).userId, idParam(req), input) });
  });

  // Pictures (FEED_PLAN F8): one per request, so each has its own progress and retry in the app.
  routes.add({ method: 'post', path: '/tutor/sessions/:id/images', ...tutorOnly }, singleImage('image'), async (req, res) => {
    if (!req.file) throw badRequest('file_required', 'Choose a picture to upload.');
    res.status(201).json(await addSessionPicture(deps, authOf(req).userId, idParam(req), req.file.buffer));
  });

  routes.add({ method: 'put', path: '/tutor/sessions/:id/images/order', ...tutorOnly }, async (req, res) => {
    res.json(await reorderSessionPictures(authOf(req).userId, idParam(req), parse(pictureOrderSchema, req.body ?? {})));
  });

  routes.add({ method: 'delete', path: '/tutor/sessions/:id/images/:imageId', ...tutorOnly }, async (req, res) => {
    res.json(await removeSessionPicture(deps, authOf(req).userId, idParam(req), idParam(req, 'imageId')));
  });

  routes.add({ method: 'post', path: '/tutor/sessions/:id/slots', ...tutorOnly }, async (req, res) => {
    const input = parse(createSlotsSchema, req.body ?? {});
    res.status(201).json({ slots: await createSlots(deps, authOf(req).userId, idParam(req), input) });
  });

  // What the tutor may open right now, and every tier, so the app can show what's ahead.
  routes.add({ method: 'get', path: '/tutor/limits', ...tutorOnly }, async (req, res) => {
    res.json({
      seats: await getSeatLimit(deps, authOf(req).userId),
      seatTiers: deps.config.business.slotSeatsByLevel,
      slot: RULES.slot,
    });
  });

  routes.add({ method: 'get', path: '/tutor/slots', ...tutorOnly }, async (req, res) => {
    res.json(await listOwnSlots(deps, authOf(req).userId, parse(ownSlotsSchema, req.query)));
  });

  routes.add({ method: 'patch', path: '/tutor/slots/:id', ...tutorOnly }, async (req, res) => {
    const input = parse(updateSlotSchema, req.body ?? {});
    res.json({ slot: await updateSlot(deps, authOf(req).userId, idParam(req), input) });
  });

  routes.add({ method: 'post', path: '/tutor/slots/:id/cancel', ...tutorOnly }, async (req, res) => {
    const input = parse(cancelSlotSchema, req.body ?? {});
    // Everyone booked gets their Honey and voucher back, and is told.
    const { slot, refunded } = await cancelSlotWithRefunds(deps, {
      slotId: idParam(req),
      tutorId: authOf(req).userId,
      by: 'tutor',
      reason: input.reason,
    });
    res.json({ slot: toSlotView(slot), refunded });
  });
}
