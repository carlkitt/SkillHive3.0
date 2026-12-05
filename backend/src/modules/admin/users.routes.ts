import type { Deps } from '../../deps.js';
import type { Routes } from '../../http/routes.js';
import { idParam, pageSchema, parse } from '../../http/validate.js';
import {
  adminUpdateUser,
  adminUpdateUserSchema,
  adminUserListSchema,
  getAdminUser,
  listUsers,
  resetUserPassword,
  setUserStatus,
  userStatusSchema,
} from '../users/admin-users.service.js';
import { adjustHoney, adjustHoneySchema, listTransactions } from '../wallet/wallet.service.js';
import { adminContext, adminOnly } from './context.js';

const honeyAdjustBodySchema = adjustHoneySchema.omit({ userId: true });

/** The Users page: search, profile corrections, deactivation, password reset, Honey corrections. */
export function registerAdminUserRoutes(deps: Deps, routes: Routes): void {
  routes.add({ method: 'get', path: '/admin/users', ...adminOnly }, async (req, res) => {
    res.json(await listUsers(deps, parse(adminUserListSchema, req.query)));
  });

  routes.add({ method: 'get', path: '/admin/users/:id', ...adminOnly }, async (req, res) => {
    res.json({ user: await getAdminUser(deps, idParam(req)) });
  });

  routes.add({ method: 'patch', path: '/admin/users/:id', ...adminOnly }, async (req, res) => {
    res.json({ user: await adminUpdateUser(deps, idParam(req), parse(adminUpdateUserSchema, req.body ?? {}), adminContext(req)) });
  });

  routes.add({ method: 'post', path: '/admin/users/:id/status', ...adminOnly }, async (req, res) => {
    res.json({ user: await setUserStatus(deps, idParam(req), parse(userStatusSchema, req.body ?? {}), adminContext(req)) });
  });

  routes.add({ method: 'post', path: '/admin/users/:id/reset-password', ...adminOnly }, async (req, res) => {
    // The temporary password is in this response only; it is never stored or logged in plain text.
    res.set('Cache-Control', 'no-store').json(await resetUserPassword(deps, idParam(req), adminContext(req)));
  });

  routes.add({ method: 'get', path: '/admin/users/:id/transactions', ...adminOnly }, async (req, res) => {
    const id = idParam(req);
    await getAdminUser(deps, id); // 404 for an unknown user rather than an empty list
    res.json(await listTransactions(String(id), parse(pageSchema, req.query)));
  });

  routes.add({ method: 'post', path: '/admin/users/:id/honey-adjust', ...adminOnly }, async (req, res) => {
    const id = idParam(req);
    await getAdminUser(deps, id);
    const input = parse(honeyAdjustBodySchema, req.body ?? {});
    const { adminId, meta } = adminContext(req);
    res.json({ wallet: await adjustHoney(deps, adminId, { ...input, userId: String(id) }, meta) });
  });
}
