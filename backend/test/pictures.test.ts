import { readdir } from 'node:fs/promises';
import path from 'node:path';
import { Types } from 'mongoose';
import sharp from 'sharp';
import request from 'supertest';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { AuditLog } from '../src/models/audit-log.js';
import { Notification } from '../src/models/notification.js';
import { Slot } from '../src/models/slot.js';
import { TutoringSession } from '../src/models/tutoring-session.js';
import { createSession } from '../src/modules/tutor/sessions.service.js';
import { setupTestApp, type TestHarness } from './helpers/app.js';
import { bearer, createTestCategory, createTestTutor, createTestUser, loginAs, testImage, type ErrorBody } from './helpers/factories.js';

const HOUR = 3_600_000;

let t: TestHarness;
let categoryId: Types.ObjectId;
const id: Record<string, string> = {};
const token: Record<string, string> = {};
let adminToken: string;

beforeAll(async () => {
  t = await setupTestApp();
  categoryId = (await createTestCategory({ name: 'Pictures' }))._id;
  id['maria'] = (await createTestTutor(t.deps, { username: 'p.maria', fullName: 'Maria Santos' })).id;
  id['jorge'] = (await createTestTutor(t.deps, { username: 'p.jorge', fullName: 'Jorge Lim' })).id;
  id['ana'] = (await createTestUser(t.deps, { username: 'p.ana', fullName: 'Ana Lim' })).id;
  for (const name of ['maria', 'jorge', 'ana']) token[name] = (await loginAs(t.app, `p.${name}`)).accessToken;
  await createTestUser(t.deps, { username: 'p.admin', roles: ['admin'] });
  adminToken = (await loginAs(t.adminApp, 'p.admin')).accessToken;
});

afterAll(async () => {
  await t.close();
});

// ---------------------------------------------------------------------------------------------
// Helpers

interface ImageView {
  id: string;
  cardUrl: string;
  fullUrl: string;
  width: number;
  height: number;
  color: string;
}
interface PicturesBody {
  images: ImageView[];
  image?: ImageView;
}

const api = (p: string) => `/api/v1${p}`;
const as = (who: string) => {
  const auth = bearer(token[who]!);
  return {
    get: (p: string) => request(t.app).get(api(p)).set('Authorization', auth),
    put: (p: string, body: object = {}) => request(t.app).put(api(p)).set('Authorization', auth).send(body),
    delete: (p: string) => request(t.app).delete(api(p)).set('Authorization', auth),
    upload: (sessionId: string, file: Buffer, filename = 'photo.jpg') =>
      request(t.app).post(api(`/tutor/sessions/${sessionId}/images`)).set('Authorization', auth).attach('image', file, filename),
  };
};
const admin = {
  get: (p: string) => request(t.adminApp).get(api(p)).set('Authorization', bearer(adminToken)),
  post: (p: string, body: object = {}) => request(t.adminApp).post(api(p)).set('Authorization', bearer(adminToken)).send(body),
};
const errorCode = (res: request.Response) => (res.body as ErrorBody).error?.code;

let titleCounter = 0;
async function newSession(tutor = 'maria') {
  titleCounter += 1;
  return (
    await createSession(t.deps, id[tutor]!, {
      categoryId,
      title: `Picture session ${titleCounter}`,
      description: 'A session for the picture tests, long enough to pass.',
      skills: [],
      priceHoney: 20,
    })
  ).id;
}

/** A plain picture of any size and colour. */
function picture(width: number, height: number, format: 'jpeg' | 'png' | 'webp' | 'gif' = 'jpeg', background = '#2E86AB') {
  const image = sharp({ create: { width, height, channels: 3, background } });
  return (format === 'png' ? image.png() : format === 'webp' ? image.webp() : format === 'gif' ? image.gif() : image.jpeg()).toBuffer();
}

const sessionFiles = async () => (await readdir(path.join(t.uploadsDir, 'sessions')).catch(() => [] as string[])).sort();
const fileName = (url: string) => url.split('/').at(-1)!;
const storedImages = async (sessionId: string) => (await TutoringSession.findById(sessionId).lean())!.images;

async function fetchPicture(url: string) {
  return request(t.app).get(url).buffer(true);
}

// ---------------------------------------------------------------------------------------------

describe('adding pictures to a session', () => {
  it('stores a card and a full size as WebP, upright and without metadata, served to anyone', async () => {
    const session = await newSession();
    // A sideways phone photo: 64×48 pixels with "rotate 90°" in its EXIF, plus a location marker.
    const sideways = await sharp(await testImage('jpeg', true)).withMetadata({ orientation: 6 }).jpeg().toBuffer();
    const res = await as('maria').upload(session, sideways);
    expect(res.status, JSON.stringify(res.body)).toBe(201);
    const body = res.body as PicturesBody;
    const image = body.image!;
    expect(body.images).toEqual([image]);
    expect(image.cardUrl).toMatch(/^\/api\/v1\/files\/sessions\/[A-Za-z0-9_-]{22}-card\.webp$/);
    expect(image.fullUrl).toBe(image.cardUrl.replace('-card.webp', '-full.webp'));
    expect([image.width, image.height]).toEqual([48, 64]);
    expect(image.color).toMatch(/^#[0-9a-f]{6}$/);

    for (const url of [image.cardUrl, image.fullUrl]) {
      const file = await fetchPicture(url); // no sign-in needed
      expect(file.status).toBe(200);
      expect(file.headers['content-type']).toBe('image/webp');
      expect(file.headers['cache-control']).toBe('public, max-age=31536000, immutable');
      const meta = await sharp(file.body as Buffer).metadata();
      expect([meta.width, meta.height]).toEqual([48, 64]); // small pictures are never enlarged
      expect(meta.exif).toBeUndefined();
      expect(meta.orientation).toBeUndefined();
    }
    expect(await sessionFiles()).toEqual([fileName(image.cardUrl), fileName(image.fullUrl)].sort());
  });

  it('shrinks a big photo: the card to 1080 wide, the full size to 2048 on its longer side', async () => {
    const session = await newSession();
    const res = await as('maria').upload(session, await picture(3000, 1500, 'png'), 'wide.png');
    expect(res.status).toBe(201);
    const image = (res.body as PicturesBody).image!;
    expect([image.width, image.height]).toEqual([2048, 1024]);
    const card = await sharp((await fetchPicture(image.cardUrl)).body as Buffer).metadata();
    expect([card.width, card.height]).toEqual([1080, 540]);
    const full = (await fetchPicture(image.fullUrl)).body as Buffer;
    expect((await sharp(full).metadata()).width).toBe(2048);

    // A tall one fits inside 1080×2160 as a card.
    const tall = (await as('maria').upload(session, await picture(1200, 4000), 'tall.jpg')).body as PicturesBody;
    const tallCard = await sharp((await fetchPicture(tall.image!.cardUrl)).body as Buffer).metadata();
    expect([tallCard.width, tallCard.height]).toEqual([648, 2160]);
    expect([tall.image!.width, tall.image!.height]).toEqual([614, 2048]);
  });

  it('takes JPEG, PNG and WebP and refuses anything else, or a file over 5 MB', async () => {
    const session = await newSession();
    for (const format of ['jpeg', 'png', 'webp'] as const) {
      expect((await as('maria').upload(session, await picture(40, 30, format), `x.${format}`)).status, format).toBe(201);
    }
    const before = await sessionFiles();
    for (const [file, name] of [
      [await picture(40, 30, 'gif'), 'x.gif'],
      [Buffer.from('not a picture at all'), 'x.jpg'],
    ] as const) {
      const res = await as('maria').upload(session, file, name);
      expect(res.status, name).toBe(400);
      expect(errorCode(res)).toBe('invalid_image');
    }
    const huge = await as('maria').upload(session, Buffer.alloc(5 * 1024 * 1024 + 1, 1), 'huge.jpg');
    expect(huge.status).toBe(413);
    expect(errorCode(huge)).toBe('file_too_large');

    const none = await request(t.app)
      .post(api(`/tutor/sessions/${session}/images`))
      .set('Authorization', bearer(token['maria']!))
      .field('x', 'y');
    expect(errorCode(none)).toBe('file_required');
    expect(await sessionFiles()).toEqual(before);
    expect(await storedImages(session)).toHaveLength(3);
  });

  it('allows six; four uploads at once with five there still leave exactly six', async () => {
    const session = await newSession();
    for (let i = 0; i < 5; i++) expect((await as('maria').upload(session, await picture(20, 20))).status).toBe(201);
    const filesBefore = (await sessionFiles()).length;

    const results = await Promise.all(Array.from({ length: 4 }, async () => as('maria').upload(session, await picture(20, 20))));
    expect(results.map((r) => r.status).sort()).toEqual([201, 409, 409, 409]);
    expect(results.filter((r) => r.status === 409).every((r) => errorCode(r) === 'too_many_images')).toBe(true);
    expect(await storedImages(session)).toHaveLength(6);
    // The refused uploads left no files behind.
    expect(await sessionFiles()).toHaveLength(filesBefore + 2);

    const seventh = await as('maria').upload(session, await picture(20, 20));
    expect(seventh.status).toBe(409);
    expect(errorCode(seventh)).toBe('too_many_images');
  });

  it('only the session’s own tutor can add, order or remove its pictures', async () => {
    const session = await newSession();
    const own = ((await as('maria').upload(session, await picture(20, 20))).body as PicturesBody).image!;
    expect((await as('jorge').upload(session, await picture(20, 20))).status).toBe(404);
    expect((await as('ana').upload(session, await picture(20, 20))).status).toBe(403);
    expect((await as('jorge').put(`/tutor/sessions/${session}/images/order`, { ids: [own.id] })).status).toBe(404);
    expect((await as('jorge').delete(`/tutor/sessions/${session}/images/${own.id}`)).status).toBe(404);
    expect(await storedImages(session)).toHaveLength(1);
  });
});

describe('ordering and removing pictures', () => {
  let session: string;
  let images: ImageView[];

  beforeAll(async () => {
    session = await newSession();
    for (const colour of ['#AA0000', '#00AA00', '#0000AA']) {
      images = ((await as('maria').upload(session, await picture(30, 30, 'png', colour))).body as PicturesBody).images;
    }
  });

  it('reorders when every picture is listed once; the first is the cover', async () => {
    const [a, b, c] = images.map((i) => i.id);
    for (const ids of [[a, b], [a, b, b], [a, b, String(new Types.ObjectId())], [a, b, c, a]]) {
      const res = await as('maria').put(`/tutor/sessions/${session}/images/order`, { ids });
      expect(res.status, JSON.stringify(ids)).toBe(400);
      expect(errorCode(res)).toBe('order_mismatch');
    }
    const res = await as('maria').put(`/tutor/sessions/${session}/images/order`, { ids: [c, a, b] });
    expect(res.status).toBe(200);
    expect((res.body as PicturesBody).images.map((i) => i.id)).toEqual([c, a, b]);

    // Lists, the session page and the tutor's own list all follow the new order.
    await Slot.create([
      {
        session,
        tutor: id['maria'],
        startsAt: new Date(t.clock.now().getTime() + 30 * HOUR),
        endsAt: new Date(t.clock.now().getTime() + 31 * HOUR),
        capacity: 1,
      },
    ]);
    const list = await request(t.app).get(api(`/categories/${String(categoryId)}/sessions?limit=50`));
    const card = (list.body as { items: { id: string; cover: string | null }[] }).items.find((s) => s.id === session);
    expect(card!.cover).toBe(images[2]!.cardUrl);
    const detail = await request(t.app).get(api(`/sessions/${session}`));
    expect((detail.body as { session: { images: ImageView[] } }).session.images.map((i) => i.id)).toEqual([c, a, b]);
    const mine = await as('maria').get('/tutor/sessions');
    const own = (mine.body as { sessions: { id: string; images: ImageView[] }[] }).sessions.find((s) => s.id === session);
    expect(own!.images.map((i) => i.id)).toEqual([c, a, b]);
  });

  it('removing one deletes both of its files, and a second removal finds nothing', async () => {
    const coverId = String((await storedImages(session))[0]!._id);
    const gone = images.find((i) => i.id === coverId)!;
    const res = await as('maria').delete(`/tutor/sessions/${session}/images/${gone.id}`);
    expect(res.status).toBe(200);
    expect((res.body as PicturesBody).images.map((i) => i.id)).not.toContain(gone.id);
    expect(await sessionFiles()).not.toContain(fileName(gone.cardUrl));
    expect(await sessionFiles()).not.toContain(fileName(gone.fullUrl));
    expect((await fetchPicture(gone.cardUrl)).status).toBe(404);

    const again = await as('maria').delete(`/tutor/sessions/${session}/images/${gone.id}`);
    expect(again.status).toBe(404);
  });

  it('never serves a file outside the session pictures, or a name that is not one', async () => {
    for (const name of ['..%2F..%2Fpackage.json', 'AAAAAAAAAAAAAAAAAAAAAA.webp', 'AAAAAAAAAAAAAAAAAAAAAA-thumb.webp', 'AAAAAAAAAAAAAAAAAAAAAA-card.webp']) {
      expect((await request(t.app).get(api(`/files/sessions/${name}`))).status, name).toBe(404);
    }
  });
});

describe('admins and pictures', () => {
  it('lists every picture, newest first, with its session and tutor', async () => {
    const session = await newSession('jorge');
    t.clock.advanceMinutes(1);
    const latest = ((await as('jorge').upload(session, await picture(25, 25))).body as PicturesBody).image!;
    const res = await admin.get('/admin/session-images?limit=5');
    expect(res.status).toBe(200);
    const recent = res.body as { items: (ImageView & { session: { id: string; title: string }; tutor: { fullName: string } })[]; hasMore: boolean };
    const [top] = recent.items;
    expect(top).toMatchObject({
      id: latest.id,
      cardUrl: latest.cardUrl,
      session: { id: session, title: `Picture session ${titleCounter}`, active: true },
      tutor: { id: id['jorge'], fullName: 'Jorge Lim' },
    });
    expect(recent.hasMore).toBe(true);
    // Not on the public listener.
    expect((await request(t.app).get(api('/admin/session-images')).set('Authorization', bearer(adminToken))).status).toBe(404);
  });

  it('removes one with a reason: audited, files deleted, and the tutor is told why', async () => {
    const session = await newSession('jorge');
    const image = ((await as('jorge').upload(session, await picture(25, 25))).body as PicturesBody).image!;
    const removeUrl = `/admin/sessions/${session}/images/${image.id}/remove`;

    const noReason = await admin.post(removeUrl, { reason: 'x' });
    expect(noReason.status).toBe(400);
    const res = await admin.post(removeUrl, { reason: 'Shows a student’s face without permission.' });
    expect(res.status).toBe(200);
    expect((res.body as PicturesBody).images).toEqual([]);
    expect(await sessionFiles()).not.toContain(fileName(image.fullUrl));

    const audit = await AuditLog.findOne({ action: 'session.image_removed' }).lean();
    expect(audit).toMatchObject({
      target: { kind: 'session' },
      details: { imageId: image.id, reason: 'Shows a student’s face without permission.' },
    });
    expect(String(audit!.target!.id)).toBe(session);
    const told = await Notification.findOne({ user: id['jorge'], type: 'session.image_removed' }).lean();
    expect(told).toMatchObject({
      title: 'A picture was removed',
      body: `A picture was removed from Picture session ${titleCounter}: Shows a student’s face without permission.`,
      data: { sessionId: session },
    });

    expect((await admin.post(removeUrl, { reason: 'Again, please.' })).status).toBe(404);
  });
});
