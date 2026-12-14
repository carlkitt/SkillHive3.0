import { createHash } from 'node:crypto';
import { existsSync } from 'node:fs';
import { readdir } from 'node:fs/promises';
import path from 'node:path';
import request from 'supertest';
import { afterAll, beforeAll, beforeEach, describe, expect, it } from 'vitest';
import { AppRelease } from '../src/models/app-release.js';
import { AuditLog } from '../src/models/audit-log.js';
import { compareVersions } from '../src/modules/updates/updates.service.js';
import { setupTestApp, type TestHarness } from './helpers/app.js';
import { bearer, createTestUser, loginAs, type ErrorBody } from './helpers/factories.js';

let t: TestHarness;
let adminToken: string;

beforeAll(async () => {
  t = await setupTestApp();
  await createTestUser(t.deps, { username: 'updates.admin', roles: ['admin'] });
  adminToken = (await loginAs(t.adminApp, 'updates.admin')).accessToken;
});

afterAll(async () => {
  await t.close();
});

beforeEach(async () => {
  await AppRelease.deleteMany({});
});

interface ReleaseBody {
  id: string;
  platform: string;
  version: string;
  build: number | null;
  file: string;
  url: string;
  sha256: string;
  size: number;
  notes: string;
  changes: { kind: string; area: string | null; summary: string }[];
  publishedAt: string;
}

const bytesOf = (label: string) => Buffer.from(`installer bytes for ${label} `.repeat(200));
const sha256 = (bytes: Buffer) => createHash('sha256').update(bytes).digest('hex');

function publish(fields: Record<string, string>, file?: { bytes?: Buffer; name: string }) {
  let req = request(t.adminApp).post('/api/v1/admin/updates').set('Authorization', bearer(adminToken));
  for (const [key, value] of Object.entries(fields)) req = req.field(key, value);
  if (file) req = req.attach('file', file.bytes ?? bytesOf(file.name), file.name);
  return req;
}

async function published(platform: 'windows' | 'android', version: string, build?: number): Promise<ReleaseBody> {
  const file = platform === 'windows' ? `SkillHive-Setup-${version}.exe` : `SkillHive-${version}.apk`;
  const fields: Record<string, string> = { platform, version };
  if (build !== undefined) fields['build'] = String(build);
  const res = await publish(fields, { name: file });
  expect(res.status, JSON.stringify(res.body)).toBe(201);
  return (res.body as { release: ReleaseBody }).release;
}

const latest = (platform?: string) => request(t.app).get('/api/v1/updates/latest').query(platform === undefined ? {} : { platform });

async function leftInIncoming(): Promise<string[]> {
  try {
    return await readdir(path.join(t.releasesDir, '.incoming'));
  } catch {
    return [];
  }
}

describe('app updates', () => {
  it('with nothing published, every app is told there is nothing newer', async () => {
    for (const platform of ['windows', 'android', 'ios', '', undefined]) {
      const res = await latest(platform);
      expect(res.status, String(platform)).toBe(200);
      expect(res.body).toEqual({ latest: null });
    }
  });

  it('an admin publishes a Windows build; apps are offered it and download exactly those bytes', async () => {
    const bytes = bytesOf('2.0.1');
    const changes = [
      { kind: 'feature', area: 'Settings', summary: 'Update SkillHive from inside the app.' },
      { kind: 'fix', area: '', summary: 'Signing in no longer hangs on a slow connection.' },
    ];
    const res = await publish(
      { platform: 'windows', version: '2.0.1', build: '2', notes: 'Faster and friendlier.', changes: JSON.stringify(changes) },
      { bytes, name: 'SkillHive-Setup-2.0.1.exe' },
    );
    expect(res.status, JSON.stringify(res.body)).toBe(201);
    const release = (res.body as { release: ReleaseBody }).release;
    expect(release).toMatchObject({
      platform: 'windows',
      version: '2.0.1',
      build: 2,
      file: 'SkillHive-Setup-2.0.1.exe',
      url: `/api/v1/updates/${release.id}/file`,
      sha256: sha256(bytes),
      size: bytes.length,
      notes: 'Faster and friendlier.',
      changes: [
        { kind: 'feature', area: 'Settings', summary: 'Update SkillHive from inside the app.' },
        { kind: 'fix', area: null, summary: 'Signing in no longer hangs on a slow connection.' },
      ],
    });

    // Anyone may ask, signed in or not.
    expect((await latest('windows')).body).toEqual({ latest: release });
    expect((await latest('WINDOWS')).body).toEqual({ latest: release });
    expect((await latest('android')).body).toEqual({ latest: null });

    const download = await request(t.app).get(release.url).buffer(true);
    expect(download.status).toBe(200);
    expect(download.headers['content-type']).toBe('application/octet-stream');
    expect(download.headers['content-disposition']).toContain('SkillHive-Setup-2.0.1.exe');
    expect(download.headers['content-length']).toBe(String(bytes.length));
    expect(Buffer.compare(download.body as Buffer, bytes)).toBe(0);

    // The admin's list shows what is kept.
    const list = await request(t.adminApp).get('/api/v1/admin/updates').set('Authorization', bearer(adminToken));
    expect(list.status).toBe(200);
    expect(list.body).toEqual({ releases: [release] });
  });

  it('keeps Windows and Android builds apart, each only as its own kind of file', async () => {
    const windows = await published('windows', '2.0.1', 2);
    const android = await published('android', '2.0.1', 2);
    expect((await latest('windows')).body).toMatchObject({ latest: { id: windows.id, file: 'SkillHive-Setup-2.0.1.exe' } });
    expect((await latest('android')).body).toMatchObject({ latest: { id: android.id, file: 'SkillHive-2.0.1.apk' } });

    for (const [platform, name] of [
      ['windows', 'SkillHive-2.0.2.apk'],
      ['android', 'SkillHive-Setup-2.0.2.exe'],
    ] as const) {
      const res = await publish({ platform, version: '2.0.2', build: '3' }, { name });
      expect(res.status, name).toBe(400);
      expect((res.body as ErrorBody).error.code).toBe('invalid_file_name');
    }
  });

  it('refuses a publish that is incomplete or unclear, and leaves nothing behind', async () => {
    const exe = { name: 'SkillHive-Setup-2.0.1.exe' };
    const refused: [Record<string, string>, { name: string } | undefined, string][] = [
      [{ version: '2.0.1' }, exe, 'validation_failed'],
      [{ platform: 'ios', version: '2.0.1' }, exe, 'validation_failed'],
      [{ platform: 'windows', version: '2.1' }, exe, 'validation_failed'],
      [{ platform: 'windows', version: '2.0.1', build: 'two' }, exe, 'validation_failed'],
      [{ platform: 'windows', version: '2.0.1', changes: 'not json' }, exe, 'validation_failed'],
      [{ platform: 'windows', version: '2.0.1', changes: JSON.stringify([{ kind: 'rewrite', summary: 'Everything.' }]) }, exe, 'validation_failed'],
      [{ platform: 'windows', version: '2.0.1', changes: JSON.stringify([{ kind: 'fix', summary: '' }]) }, exe, 'validation_failed'],
      [{ platform: 'windows', version: '2.0.1' }, undefined, 'file_required'],
      [{ platform: 'windows', version: '2.0.1' }, { name: 'Skill Hive Setup.exe' }, 'invalid_file_name'],
      [{ platform: 'windows', version: '2.0.1' }, { name: '.hidden.exe' }, 'invalid_file_name'],
    ];
    for (const [fields, file, code] of refused) {
      const res = await publish(fields, file);
      expect(res.status, `${JSON.stringify(fields)} ${file?.name}`).toBe(400);
      expect((res.body as ErrorBody).error.code).toBe(code);
    }
    expect(await AppRelease.countDocuments()).toBe(0);
    expect(await leftInIncoming()).toEqual([]);
  });

  it('only takes a version newer than the build already published for that platform', async () => {
    await published('windows', '2.0.1', 2);
    const notNewer: Record<string, string>[] = [
      { version: '2.0.1', build: '2' },
      { version: '2.0.0', build: '9' },
      // Without a build number only the three numbers count, and they are the same.
      { version: '2.0.1' },
    ];
    for (const fields of notNewer) {
      const res = await publish({ platform: 'windows', ...fields }, { name: 'SkillHive-Setup-2.0.1.exe' });
      expect(res.status, JSON.stringify(fields)).toBe(409);
      expect((res.body as ErrorBody).error.code).toBe('version_not_newer');
    }
    expect(await leftInIncoming()).toEqual([]);

    await published('windows', '2.0.1', 3);
    await published('windows', '2.1.0');
    // Android has a line of its own.
    await published('android', '2.0.0', 1);
  });

  it('keeps the newest two builds of each platform and deletes the rest, files included', async () => {
    const first = await published('windows', '2.0.1', 2);
    const second = await published('windows', '2.0.2', 3);
    const android = await published('android', '2.0.1', 2);
    const third = await published('windows', '2.0.3', 4);

    const list = await request(t.adminApp).get('/api/v1/admin/updates').set('Authorization', bearer(adminToken));
    expect((list.body as { releases: ReleaseBody[] }).releases.map((r) => `${r.platform} ${r.version}`)).toEqual([
      'windows 2.0.3',
      'android 2.0.1',
      'windows 2.0.2',
    ]);

    expect(existsSync(path.join(t.releasesDir, `${first.id}.exe`))).toBe(false);
    for (const kept of [second, third]) expect(existsSync(path.join(t.releasesDir, `${kept.id}.exe`))).toBe(true);
    expect(existsSync(path.join(t.releasesDir, `${android.id}.apk`))).toBe(true);

    const gone = await request(t.app).get(first.url);
    expect(gone.status).toBe(404);
    expect((gone.body as ErrorBody).error.code).toBe('not_found');
  });

  it('a download of a build that was never published is 404', async () => {
    for (const url of ['/api/v1/updates/0123456789abcdef01234567/file', '/api/v1/updates/latest-build/file']) {
      const res = await request(t.app).get(url);
      expect(res.status, url).toBe(404);
    }
  });

  it('every publish is audited', async () => {
    const release = await published('android', '2.0.4', 7);
    const entry = await AuditLog.findOne({ action: 'app.release_published', 'target.id': release.id }).lean();
    expect(entry).toMatchObject({
      actorRoles: ['admin'],
      details: { platform: 'android', version: '2.0.4+7', file: 'SkillHive-2.0.4.apk', sha256: release.sha256 },
    });
  });
});

describe('compareVersions', () => {
  it('compares the three numbers, then the build number when both have one', () => {
    expect(compareVersions({ version: '2.0.1' }, { version: '2.0.0' })).toBeGreaterThan(0);
    expect(compareVersions({ version: '2.0.10' }, { version: '2.0.9' })).toBeGreaterThan(0);
    expect(compareVersions({ version: '1.9.9' }, { version: '2.0.0' })).toBeLessThan(0);
    expect(compareVersions({ version: '2.0.1', build: 3 }, { version: '2.0.1', build: 2 })).toBeGreaterThan(0);
    expect(compareVersions({ version: '2.0.1', build: 3 }, { version: '2.0.1', build: null })).toBe(0);
  });
});
