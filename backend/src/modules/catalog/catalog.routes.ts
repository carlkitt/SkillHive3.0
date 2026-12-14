import type { Deps } from '../../deps.js';
import type { Routes } from '../../http/routes.js';
import { idParam, parse } from '../../http/validate.js';
import {
  categorySessionsSchema,
  featuredSchema,
  featuredTutors,
  getSession,
  getTutorProfile,
  listCategories,
  listCategorySessions,
  listSessionSlots,
  search,
  searchSchema,
} from './catalog.service.js';

/** Browsing is public: the login screen offers "browse as guest" (proposal page 12). */
export function registerCatalogRoutes(deps: Deps, routes: Routes): void {
  routes.add({ method: 'get', path: '/categories', access: 'public' }, async (_req, res) => {
    res.json({ categories: await listCategories() });
  });

  routes.add({ method: 'get', path: '/categories/:id/sessions', access: 'public' }, async (req, res) => {
    res.json(await listCategorySessions(deps, idParam(req), parse(categorySessionsSchema, req.query)));
  });

  routes.add({ method: 'get', path: '/featured-tutors', access: 'public' }, async (req, res) => {
    res.json(await featuredTutors(deps, parse(featuredSchema, req.query)));
  });

  routes.add({ method: 'get', path: '/search', access: 'public' }, async (req, res) => {
    res.json(await search(deps, parse(searchSchema, req.query)));
  });

  // Optional sign-in: guests see the page; a signed-in user also sees their reaction and follow.
  routes.add({ method: 'get', path: '/sessions/:id', access: 'optional' }, async (req, res) => {
    res.json({ session: await getSession(deps, idParam(req), req.auth?.userId ?? null) });
  });

  routes.add({ method: 'get', path: '/sessions/:id/slots', access: 'public' }, async (req, res) => {
    res.json({ slots: await listSessionSlots(deps, idParam(req)) });
  });

  routes.add({ method: 'get', path: '/tutors/:id', access: 'optional' }, async (req, res) => {
    res.json(await getTutorProfile(deps, idParam(req), req.auth?.userId ?? null));
  });
}
