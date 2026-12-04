import type { NextFunction, Response } from 'express';
import type { Audience, Deps } from '../../deps.js';
import { notFound } from '../../lib/errors.js';
import type { Routes } from '../../http/routes.js';
import type { FileKind } from './storage.js';

/**
 * Uploaded files are never served as a public folder: each kind has its own access rule.
 * Avatars: any signed-in user. ID photos: admins, on the admin listener only.
 * (Receipts arrive with cash-outs in Phase 3.)
 */
export function registerFileRoutes(deps: Deps, routes: Routes, audience: Audience): void {
  const serve = (kind: FileKind) => (req: { params: { name?: string } }, res: Response, next: NextFunction) => {
    const file = deps.storage.resolve(`${kind}/${req.params.name ?? ''}`);
    if (!file) throw notFound();
    res.sendFile(file, { headers: { 'Cache-Control': 'private, max-age=86400, immutable' } }, (err) => {
      if (!err || res.headersSent) return;
      next((err as { status?: number }).status === 404 ? notFound() : err);
    });
  };

  routes.add({ method: 'get', path: '/files/avatars/:name', access: 'user' }, serve('avatars'));

  if (audience === 'admin') {
    routes.add({ method: 'get', path: '/files/ids/:name', access: 'roles', roles: ['admin'] }, serve('ids'));
  }
}
