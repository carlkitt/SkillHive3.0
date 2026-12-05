import type { Deps } from '../../deps.js';
import type { Routes } from '../../http/routes.js';
import { authOf, clientMeta, idParam, parse } from '../../http/validate.js';
import { endLive, forceEndLive, forceEndSchema, goLive, joinCall, listLiveSessions } from './live.service.js';

/** Going live, joining the call and ending it (public listener). */
export function registerLiveRoutes(deps: Deps, routes: Routes): void {
  const tutorOnly = { access: 'roles', roles: ['tutor'] } as const;

  routes.add({ method: 'post', path: '/slots/:id/live/start', ...tutorOnly }, async (req, res) => {
    res.json(await goLive(deps, authOf(req).userId, idParam(req)));
  });

  routes.add({ method: 'post', path: '/slots/:id/live/token', access: 'user' }, async (req, res) => {
    res.json(await joinCall(deps, authOf(req).userId, idParam(req)));
  });

  routes.add({ method: 'post', path: '/slots/:id/live/end', ...tutorOnly }, async (req, res) => {
    res.json(await endLive(deps, authOf(req).userId, idParam(req)));
  });
}

/** The admin app's Live rooms page (admin listener only). */
export function registerAdminLiveRoutes(deps: Deps, routes: Routes): void {
  const adminOnly = { access: 'roles', roles: ['admin'] } as const;

  routes.add({ method: 'get', path: '/admin/sessions/live', ...adminOnly }, async (_req, res) => {
    res.json(await listLiveSessions(deps));
  });

  routes.add({ method: 'post', path: '/admin/sessions/live/:id/end', ...adminOnly }, async (req, res) => {
    const input = parse(forceEndSchema, req.body ?? {});
    res.json(await forceEndLive(deps, idParam(req), input, { adminId: authOf(req).userId, meta: clientMeta(req) }));
  });
}
