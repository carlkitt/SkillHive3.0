import type { NextFunction, Response } from 'express';
import type { Audience, Deps } from '../../deps.js';
import { notFound } from '../../lib/errors.js';
import type { Routes } from '../../http/routes.js';
import type { FileKind } from './storage.js';

/** Files that need sign-in: cached only by the device that fetched them. */
const PRIVATE_CACHE = 'private, max-age=86400, immutable';
/** Session pictures: anyone may see them and a name is never reused, so caches keep them for a year. */
const PUBLIC_CACHE = 'public, max-age=31536000, immutable';

/** Sends a stored "kind/name" file, or 404. Names are checked against the ones we generate. */
export function sendStoredFile(deps: Deps, stored: string, res: Response, next: NextFunction, cacheControl = PRIVATE_CACHE): void {
  const file = deps.storage.resolve(stored);
  if (!file) throw notFound();
  res.sendFile(file, { headers: { 'Cache-Control': cacheControl } }, (err) => {
    if (!err || res.headersSent) return;
    next((err as { status?: number }).status === 404 ? notFound() : err);
  });
}

/**
 * Uploaded files are never served as a public folder: each kind has its own access rule.
 * Session pictures: anyone, guests included. Avatars and shop art: any signed-in user. ID photos and payout receipts: admins, on the admin
 * listener only (a tutor opens their own receipt through GET /cashouts/:id/receipt).
 */
export function registerFileRoutes(deps: Deps, routes: Routes, audience: Audience): void {
  const serve =
    (kind: FileKind, cacheControl = PRIVATE_CACHE) =>
    (req: { params: { name?: string } }, res: Response, next: NextFunction) => {
      sendStoredFile(deps, `${kind}/${req.params.name ?? ''}`, res, next, cacheControl);
    };

  routes.add({ method: 'get', path: '/files/avatars/:name', access: 'user' }, serve('avatars'));
  routes.add({ method: 'get', path: '/files/shop/:name', access: 'user' }, serve('shop'));
  // Session pictures are part of what guests browse (the feed), on both listeners (the admin
  // app's Pictures page).
  routes.add({ method: 'get', path: '/files/sessions/:name', access: 'public' }, serve('sessions', PUBLIC_CACHE));

  if (audience === 'admin') {
    const adminOnly = { access: 'roles', roles: ['admin'] } as const;
    routes.add({ method: 'get', path: '/files/ids/:name', ...adminOnly }, serve('ids'));
    routes.add({ method: 'get', path: '/files/receipts/:name', ...adminOnly }, serve('receipts'));
  }
}
