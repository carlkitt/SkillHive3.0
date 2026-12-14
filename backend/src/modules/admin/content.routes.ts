import type { Deps } from '../../deps.js';
import type { Routes } from '../../http/routes.js';
import { idParam, parse } from '../../http/validate.js';
import { listRecentPictures, recentPicturesSchema, removePictureAsAdmin, removePictureSchema } from '../pictures/pictures.service.js';
import { adminReviewsSchema, hideReviewSchema, listAdminReviews, setReviewHidden } from '../reviews/reviews.service.js';
import { adminContext, adminOnly } from './context.js';

/**
 * What learners write and tutors show, checked after the fact (FEED_PLAN F7, F9): reviews can be
 * hidden and shown again, session pictures removed. Every change is audited with its reason.
 */
export function registerAdminContentRoutes(deps: Deps, routes: Routes): void {
  routes.add({ method: 'get', path: '/admin/reviews', ...adminOnly }, async (req, res) => {
    res.json(await listAdminReviews(parse(adminReviewsSchema, req.query)));
  });

  routes.add({ method: 'post', path: '/admin/reviews/:id/hide', ...adminOnly }, async (req, res) => {
    const input = parse(hideReviewSchema, req.body ?? {});
    res.json({ review: await setReviewHidden(deps, idParam(req), input, adminContext(req)) });
  });

  routes.add({ method: 'post', path: '/admin/reviews/:id/unhide', ...adminOnly }, async (req, res) => {
    res.json({ review: await setReviewHidden(deps, idParam(req), null, adminContext(req)) });
  });

  routes.add({ method: 'get', path: '/admin/session-images', ...adminOnly }, async (req, res) => {
    res.json(await listRecentPictures(parse(recentPicturesSchema, req.query)));
  });

  // POST with a reason rather than DELETE: the admin app's DELETE sends no body.
  routes.add({ method: 'post', path: '/admin/sessions/:id/images/:imageId/remove', ...adminOnly }, async (req, res) => {
    const input = parse(removePictureSchema, req.body ?? {});
    res.json(await removePictureAsAdmin(deps, idParam(req), idParam(req, 'imageId'), input, adminContext(req)));
  });
}
