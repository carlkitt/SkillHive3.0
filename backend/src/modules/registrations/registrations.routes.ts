import type { Deps } from '../../deps.js';
import type { RateLimits } from '../../http/rate-limit.js';
import type { Routes } from '../../http/routes.js';
import { singleImage } from '../../http/upload.js';
import { parse } from '../../http/validate.js';
import { registerSchema, registrationStatus, statusSchema, submitRegistration } from './registrations.service.js';

/** Sign-up and its status check, on the public listener. Review routes are admin-only (Phase 7). */
export function registerRegistrationRoutes(deps: Deps, routes: Routes, limits: RateLimits): void {
  routes.add({ method: 'post', path: '/auth/register', access: 'public' }, limits.auth, singleImage('idPhoto'), async (req, res) => {
    const input = parse(registerSchema, req.body ?? {});
    res.status(201).json({ registration: await submitRegistration(deps, input, req.file?.buffer) });
  });

  // POST so the student ID travels in the body, not in URLs and access logs.
  routes.add({ method: 'post', path: '/auth/registration-status', access: 'public' }, limits.auth, async (req, res) => {
    res.json({ registration: await registrationStatus(parse(statusSchema, req.body ?? {})) });
  });
}
