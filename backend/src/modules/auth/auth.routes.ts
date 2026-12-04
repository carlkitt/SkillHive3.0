import type { Audience, Deps } from '../../deps.js';
import type { RateLimits } from '../../http/rate-limit.js';
import type { Routes } from '../../http/routes.js';
import { authOf, clientMeta, parse } from '../../http/validate.js';
import { changePassword, changePasswordSchema, login, loginSchema, logout, refreshSchema, refreshSession } from './auth.service.js';

export function registerAuthRoutes(deps: Deps, routes: Routes, audience: Audience, limits: RateLimits): void {
  routes.add({ method: 'post', path: '/auth/login', access: 'public' }, limits.login, async (req, res) => {
    res.json(await login(deps, audience, parse(loginSchema, req.body ?? {}), clientMeta(req)));
  });

  routes.add({ method: 'post', path: '/auth/refresh', access: 'public' }, limits.auth, async (req, res) => {
    const { refreshToken } = parse(refreshSchema, req.body ?? {});
    res.json(await refreshSession(deps, audience, refreshToken, clientMeta(req)));
  });

  // Public on purpose: logging out must work with an expired access token.
  routes.add({ method: 'post', path: '/auth/logout', access: 'public' }, limits.auth, async (req, res) => {
    const { refreshToken } = parse(refreshSchema, req.body ?? {});
    await logout(deps, refreshToken);
    res.status(204).end();
  });

  routes.add(
    { method: 'post', path: '/auth/change-password', access: 'user', allowPasswordChangeRequired: true },
    limits.auth,
    async (req, res) => {
      const input = parse(changePasswordSchema, req.body ?? {});
      res.json(await changePassword(deps, audience, authOf(req).userId, input, clientMeta(req)));
    },
  );
}
