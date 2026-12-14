import { createHash } from 'node:crypto';
import { createReadStream } from 'node:fs';
import { mkdir, rename, rm } from 'node:fs/promises';
import path from 'node:path';
import { Types } from 'mongoose';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { parse } from '../../http/validate.js';
import { badRequest, conflict } from '../../lib/errors.js';
import { AppRelease, CHANGE_KINDS, RELEASE_PLATFORMS, type AppReleaseDoc, type ReleasePlatform } from '../../models/app-release.js';
import type { AdminContext } from '../admin/context.js';
import { recordAudit } from '../audit/audit.service.js';
import { PLATFORM_EXTENSIONS } from './release-store.js';

/**
 * App updates, the way the NinoTech POS till does them: every installed SkillHive app asks
 * GET /updates/latest when it opens and every hour after; when the answer is newer than itself it
 * offers to download it, checks every byte against the SHA-256 published here, and hands over to
 * the Windows installer or to Android's. Builds are published from tool\build-installer.ps1 on
 * the admin listener.
 */

/** The biggest build accepted. The app is far smaller; this is headroom. */
export const MAX_RELEASE_BYTES = 300 * 1024 * 1024;

/**
 * Builds kept per platform: the current one and the one before it. Older ones are deleted, file
 * and all; counted per platform, so a run of Android builds never pushes out the Windows one.
 */
export const RELEASES_TO_KEEP = 2;

/** Names the app can save a build under on any machine: letters, digits, dots, dashes, underscores. */
const SAFE_FILE_NAME = /^[A-Za-z0-9][A-Za-z0-9._-]{0,99}$/;

const changeSchema = z.object({
  kind: z.enum(CHANGE_KINDS),
  area: z
    .string()
    .trim()
    .max(40)
    .nullish()
    .transform((v) => (v ? v : null)),
  summary: z.string().trim().min(1, 'Say what changed.').max(240),
});

/** The text fields of a publish (multipart, so every value arrives as a string). */
const publishSchema = z.object({
  platform: z.enum(RELEASE_PLATFORMS),
  version: z.string().trim().regex(/^\d+\.\d+\.\d+$/, 'The version is three numbers, like 2.0.1.'),
  build: z
    .string()
    .trim()
    .optional()
    .transform((v, ctx) => {
      if (!v) return null;
      if (!/^\d{1,9}$/.test(v)) {
        ctx.addIssue({ code: 'custom', message: 'The build number is a whole number.' });
        return z.NEVER;
      }
      return Number(v);
    }),
  notes: z.string().trim().max(500).default(''),
  // The version's lines from CHANGELOG.md, as JSON text.
  changes: z
    .string()
    .optional()
    .transform((text, ctx): unknown => {
      if (!text?.trim()) return [];
      try {
        return JSON.parse(text) as unknown;
      } catch {
        ctx.addIssue({ code: 'custom', message: 'The list of changes is not valid JSON.' });
        return z.NEVER;
      }
    })
    .pipe(z.array(changeSchema).max(40, 'A release lists at most 40 changes.')),
});

export type PublishInput = z.infer<typeof publishSchema>;

interface VersionLike {
  version: string;
  build?: number | null | undefined;
}

/** Compares 2.0.1+3-style versions. The build number counts only when both sides have one. */
export function compareVersions(a: VersionLike, b: VersionLike): number {
  const pa = a.version.split('.').map(Number);
  const pb = b.version.split('.').map(Number);
  for (let i = 0; i < 3; i++) {
    const diff = (pa[i] ?? 0) - (pb[i] ?? 0);
    if (diff !== 0) return diff;
  }
  if (a.build == null || b.build == null) return 0;
  return a.build - b.build;
}

const versionLabel = (v: VersionLike) => (v.build == null ? v.version : `${v.version}+${v.build}`);

/** A release as the apps read it. `url` is a path on this server, resolved against its address. */
export function presentRelease(release: AppReleaseDoc) {
  const id = release._id.toString();
  return {
    id,
    platform: release.platform,
    version: release.version,
    build: release.build ?? null,
    file: release.file,
    url: `/api/v1/updates/${id}/file`,
    sha256: release.sha256,
    size: release.size,
    notes: release.notes ?? '',
    changes: release.changes.map((c) => ({ kind: c.kind, area: c.area ?? null, summary: c.summary })),
    publishedAt: release.publishedAt.toISOString(),
  };
}

export type ReleaseView = ReturnType<typeof presentRelease>;

/**
 * The platform an app asked about, or null for one this server doesn't publish (an app from the
 * future is told "nothing newer" rather than shown an error every hour).
 */
export function readPlatform(value: unknown): ReleasePlatform | null {
  const asked = typeof value === 'string' ? value.trim().toLowerCase() : '';
  return (RELEASE_PLATFORMS as readonly string[]).includes(asked) ? (asked as ReleasePlatform) : null;
}

const newestFirst = { publishedAt: -1, _id: -1 } as const;

/** The build last published for a platform, or null when none has been. */
export async function latestRelease(platform: ReleasePlatform): Promise<ReleaseView | null> {
  const release = await AppRelease.findOne({ platform }).sort(newestFirst).lean<AppReleaseDoc>();
  return release ? presentRelease(release) : null;
}

/** Every build kept, newest first (the admin's view). */
export async function listReleases(): Promise<ReleaseView[]> {
  const releases = await AppRelease.find().sort(newestFirst).lean<AppReleaseDoc[]>();
  return releases.map(presentRelease);
}

/** A kept build and where its file is, or null when there is no such release (any more). */
export async function releaseFile(deps: Deps, id: Types.ObjectId): Promise<{ release: AppReleaseDoc; path: string } | null> {
  const release = await AppRelease.findById(id).lean<AppReleaseDoc>();
  return release ? { release, path: deps.releases.pathOf(release) } : null;
}

/** The uploaded build, where multer wrote it while the rest of the request arrived. */
export interface UploadedBuild {
  path: string;
  originalName: string;
}

/**
 * Makes an uploaded build the one every app of its platform is offered.
 *
 * The hash and size are measured here on the bytes that arrived, never taken from the uploader:
 * the app checks its download against them before running it. The version must be newer than the
 * platform's current build, because an installed app only ever takes a newer one (and Android
 * refuses a lower versionCode). The upload is deleted whatever happens, unless it became the
 * release's file.
 */
export async function publishRelease(
  deps: Deps,
  body: unknown,
  upload: UploadedBuild | undefined,
  ctx: AdminContext,
): Promise<ReleaseView> {
  try {
    const input = parse(publishSchema, body ?? {});
    if (!upload) throw badRequest('file_required', 'Attach the installer or APK as "file".');

    const extension = PLATFORM_EXTENSIONS[input.platform];
    const file = upload.originalName;
    if (path.basename(file) !== file || !SAFE_FILE_NAME.test(file) || !file.toLowerCase().endsWith(extension)) {
      throw badRequest(
        'invalid_file_name',
        `The ${input.platform} build is one ${extension} file with a plain name (letters, digits, dots and dashes), not "${file}".`,
      );
    }

    const current = await AppRelease.findOne({ platform: input.platform }).sort(newestFirst).lean<AppReleaseDoc>();
    if (current && compareVersions(input, current) <= 0) {
      throw conflict(
        'version_not_newer',
        `${versionLabel(input)} is not newer than ${versionLabel(current)}, the ${input.platform} build already published. ` +
          'Raise the version in pubspec.yaml and build again.',
      );
    }

    const { sha256, size } = await measure(upload.path);
    if (size === 0) throw badRequest('file_required', 'The uploaded file is empty.');

    const id = new Types.ObjectId();
    const target = deps.releases.pathOf({ _id: id, platform: input.platform });
    await mkdir(deps.releases.root, { recursive: true });
    await rename(upload.path, target);
    let release: AppReleaseDoc;
    try {
      const [created] = await AppRelease.create([
        { _id: id, ...input, file, sha256, size, publishedBy: new Types.ObjectId(ctx.adminId), publishedAt: deps.now() },
      ]);
      release = created!.toObject();
    } catch (err) {
      await rm(target, { force: true });
      throw err;
    }

    await recordAudit({
      actor: ctx.adminId,
      actorRoles: ['admin'],
      action: 'app.release_published',
      target: { kind: 'app_release', id },
      details: { platform: input.platform, version: versionLabel(input), file, sha256, size, changes: input.changes.length },
      ...ctx.meta,
    });
    await pruneReleases(deps, input.platform);
    return presentRelease(release);
  } finally {
    // Already gone when it was moved into place.
    if (upload) await rm(upload.path, { force: true });
  }
}

/** Deletes all but the newest RELEASES_TO_KEEP builds of one platform, files and records alike. */
async function pruneReleases(deps: Deps, platform: ReleasePlatform): Promise<void> {
  const stale = await AppRelease.find({ platform }).sort(newestFirst).skip(RELEASES_TO_KEEP).lean<AppReleaseDoc[]>();
  for (const release of stale) {
    await rm(deps.releases.pathOf(release), { force: true });
    await AppRelease.deleteOne({ _id: release._id });
  }
}

async function measure(file: string): Promise<{ sha256: string; size: number }> {
  const hash = createHash('sha256');
  let size = 0;
  for await (const chunk of createReadStream(file)) {
    const bytes = chunk as Buffer;
    hash.update(bytes);
    size += bytes.length;
  }
  return { sha256: hash.digest('hex'), size };
}
