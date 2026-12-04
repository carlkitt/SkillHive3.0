import type { Audience, Deps } from '../../deps.js';
import { badRequest } from '../../lib/errors.js';
import type { Routes } from '../../http/routes.js';
import { singleImage } from '../../http/upload.js';
import { authOf, parse } from '../../http/validate.js';
import { getSelf, lookupSchema, lookupUsers, setAvatar, updateSelf, updateSelfSchema } from './users.service.js';

export function registerUserRoutes(deps: Deps, routes: Routes, audience: Audience): void {
  routes.add({ method: 'get', path: '/me', access: 'user', allowPasswordChangeRequired: true }, async (req, res) => {
    res.json({ user: await getSelf(authOf(req).userId) });
  });

  routes.add({ method: 'patch', path: '/me', access: 'user' }, async (req, res) => {
    const input = parse(updateSelfSchema, req.body ?? {});
    res.json({ user: await updateSelf(authOf(req).userId, input) });
  });

  routes.add({ method: 'post', path: '/me/avatar', access: 'user' }, singleImage('avatar'), async (req, res) => {
    if (!req.file) throw badRequest('file_required', 'Choose a photo to upload.');
    res.json({ user: await setAvatar(deps, authOf(req).userId, req.file.buffer) });
  });

  if (audience === 'app') {
    routes.add({ method: 'get', path: '/users/lookup', access: 'user' }, async (req, res) => {
      const { q } = parse(lookupSchema, req.query);
      res.json({ users: await lookupUsers(authOf(req).userId, q) });
    });
  }
}
