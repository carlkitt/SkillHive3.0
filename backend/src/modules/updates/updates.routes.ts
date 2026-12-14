import { randomUUID } from 'node:crypto';
import { mkdir } from 'node:fs/promises';
import type { RequestHandler } from 'express';
import multer from 'multer';
import type { Audience, Deps } from '../../deps.js';
import type { Routes } from '../../http/routes.js';
import { idParam } from '../../http/validate.js';
import { AppError, notFound } from '../../lib/errors.js';
import { adminContext, adminOnly } from '../admin/context.js';
import { latestRelease, listReleases, MAX_RELEASE_BYTES, publishRelease, readPlatform, releaseFile } from './updates.service.js';

const gone = () => notFound('That update is no longer offered. Check for updates again.');

/**
 * Public listener: what the newest build is, and the build itself. Both are open to anyone who can
 * reach the server, signed in or not: an app that is out of date is out of date before anyone has
 * logged in to it.
 *
 * Admin listener: publishing (tool\build-installer.ps1 -Publish) and the list of kept builds.
 */
export function registerUpdateRoutes(deps: Deps, routes: Routes, audience: Audience): void {
  if (audience === 'app') {
    // ?platform=windows|android. Asked by every installed app on opening and every hour after.
    routes.add({ method: 'get', path: '/updates/latest', access: 'public' }, async (req, res) => {
      const platform = readPlatform(req.query['platform']);
      res.json({ latest: platform ? await latestRelease(platform) : null });
    });

    // Byte for byte. The app checks what arrives against the SHA-256 /updates/latest gave it, so
    // a download cut short here is caught there.
    routes.add({ method: 'get', path: '/updates/:id/file', access: 'public' }, async (req, res, next) => {
      const found = await releaseFile(deps, idParam(req));
      if (!found) throw gone();
      res.attachment(found.release.file);
      res.sendFile(
        found.path,
        { headers: { 'Content-Type': 'application/octet-stream', 'Cache-Control': 'private, max-age=86400, immutable' } },
        (err) => {
          if (!err || res.headersSent) return;
          next((err as { status?: number }).status === 404 ? gone() : err);
        },
      );
    });
    return;
  }

  routes.add({ method: 'get', path: '/admin/updates', ...adminOnly }, async (_req, res) => {
    res.json({ releases: await listReleases() });
  });

  // multipart: platform, version, build, notes, changes (JSON text) and the build itself as `file`.
  // The admin check runs before this reads a byte of the upload.
  routes.add({ method: 'post', path: '/admin/updates', ...adminOnly }, receiveBuild(deps), async (req, res) => {
    const upload = req.file ? { path: req.file.path, originalName: req.file.originalname } : undefined;
    res.status(201).json({ release: await publishRelease(deps, req.body, upload, adminContext(req)) });
  });
}

/**
 * One build in `file`, written to RELEASES_DIR/.incoming as it arrives (a build is far too big to
 * hold in memory) and moved into place once it has been checked.
 */
function receiveBuild(deps: Deps): RequestHandler {
  const upload = multer({
    storage: multer.diskStorage({
      destination: (_req, _file, done) => {
        mkdir(deps.releases.incoming, { recursive: true }).then(
          () => done(null, deps.releases.incoming),
          (err: unknown) => done(err as Error, ''),
        );
      },
      filename: (_req, _file, done) => done(null, `${randomUUID()}.part`),
    }),
    limits: { fileSize: MAX_RELEASE_BYTES, files: 1, fields: 10, fieldSize: 64 * 1024 },
  }).single('file');

  return (req, res, next) => {
    upload(req, res, (err: unknown) => {
      if (err instanceof multer.MulterError && err.code === 'LIMIT_FILE_SIZE') {
        next(new AppError(413, 'file_too_large', `A build must be ${MAX_RELEASE_BYTES / (1024 * 1024)} MB or smaller.`));
        return;
      }
      next(err);
    });
  };
}
