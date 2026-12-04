import type { Deps } from '../../deps.js';
import type { Routes } from '../../http/routes.js';
import { authOf, idParam, pageSchema, parse } from '../../http/validate.js';
import { listNotifications, markAllNotificationsRead, markNotificationRead } from './notifications.service.js';

/** The bell: your own notifications only. */
export function registerNotificationRoutes(deps: Deps, routes: Routes): void {
  routes.add({ method: 'get', path: '/notifications', access: 'user' }, async (req, res) => {
    res.json(await listNotifications(authOf(req).userId, parse(pageSchema, req.query)));
  });

  routes.add({ method: 'post', path: '/notifications/read-all', access: 'user' }, async (req, res) => {
    res.json(await markAllNotificationsRead(deps, authOf(req).userId));
  });

  routes.add({ method: 'post', path: '/notifications/:id/read', access: 'user' }, async (req, res) => {
    res.json(await markNotificationRead(deps, authOf(req).userId, idParam(req)));
  });
}
