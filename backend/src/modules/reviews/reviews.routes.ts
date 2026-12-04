import type { Deps } from '../../deps.js';
import type { Routes } from '../../http/routes.js';
import { authOf, idParam, parse } from '../../http/validate.js';
import { listSessionReviews, reviewBooking, reviewSchema, sessionReviewsSchema, toggleHelpful } from './reviews.service.js';

export function registerReviewRoutes(deps: Deps, routes: Routes): void {
  routes.add({ method: 'post', path: '/bookings/:id/review', access: 'user' }, async (req, res) => {
    const input = parse(reviewSchema, req.body ?? {});
    res.status(201).json({ review: await reviewBooking(deps, authOf(req).userId, idParam(req), input) });
  });

  routes.add({ method: 'post', path: '/reviews/:id/helpful', access: 'user' }, async (req, res) => {
    res.json(await toggleHelpful(authOf(req).userId, idParam(req)));
  });

  // Public, like the rest of the catalog (guests can read reviews).
  routes.add({ method: 'get', path: '/sessions/:id/reviews', access: 'public' }, async (req, res) => {
    res.json(await listSessionReviews(idParam(req), parse(sessionReviewsSchema, req.query)));
  });
}
