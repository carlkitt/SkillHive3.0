import request from 'supertest';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { withTransaction } from '../src/db/connect.js';
import { Slot } from '../src/models/slot.js';
import { TutoringSession } from '../src/models/tutoring-session.js';
import { credit } from '../src/modules/wallet/wallet.service.js';
import { setupTestApp, type TestHarness } from './helpers/app.js';
import { bearer, createTestCategory, createTestTutor, createTestUser, daysFromNow, loginAs, type ErrorBody } from './helpers/factories.js';

/** Each topic (slot) of a session has its own price; the session shows the lowest open one. */

let t: TestHarness;
let maria: string;
let ana: string;
let anaId: string;
let categoryId: string;

beforeAll(async () => {
  t = await setupTestApp();
  categoryId = String((await createTestCategory({ name: 'Programming' }))._id);
  await createTestTutor(t.deps, { username: 'tp.maria', fullName: 'Maria Santos', extra: { level: 3 } });
  anaId = (await createTestUser(t.deps, { username: 'tp.ana' })).id;
  maria = (await loginAs(t.app, 'tp.maria')).accessToken;
  ana = (await loginAs(t.app, 'tp.ana')).accessToken;
  await withTransaction((session) => credit(session, { userId: anaId, type: 'topup', key: 'test:tp:1' }, 500));
});

afterAll(async () => {
  await t.close();
});

const as = (token: string) => ({
  get: (path: string) => request(t.app).get(`/api/v1${path}`).set('Authorization', bearer(token)),
  post: (path: string, body: object = {}) => request(t.app).post(`/api/v1${path}`).set('Authorization', bearer(token)).send(body),
  patch: (path: string, body: object) => request(t.app).patch(`/api/v1${path}`).set('Authorization', bearer(token)).send(body),
});
const day = (days: number, hour: number) => daysFromNow(t.clock.now(), days, hour).toISOString();
const errorCode = (res: request.Response) => (res.body as ErrorBody).error.code;

interface SlotBody {
  id: string;
  topic?: string;
  description?: string;
  priceHoney?: number;
}

const sessionPrice = async (id: string) => (await TutoringSession.findById(id).lean())!.priceHoney;

describe('topic prices', () => {
  let sessionId: string;
  let basics: SlotBody;
  let advanced: SlotBody;

  it('a session is created without a price', async () => {
    const res = await as(maria).post('/tutor/sessions', {
      categoryId,
      title: 'Python for first years',
      description: 'From your first print to small programs, one topic at a time.',
      skills: ['Python'],
    });
    expect(res.status, JSON.stringify(res.body)).toBe(201);
    sessionId = (res.body as { session: { id: string; priceHoney: number } }).session.id;
    expect((res.body as { session: { priceHoney: number } }).session.priceHoney).toBe(0);
  });

  it('every topic needs its own price when the session has none', async () => {
    const res = await as(maria).post(`/tutor/sessions/${sessionId}/slots`, {
      slots: [
        { startsAt: day(2, 9), endsAt: day(2, 10), capacity: 3, topic: 'Basics', priceHoney: 40 },
        { startsAt: day(3, 9), endsAt: day(3, 10), capacity: 3, topic: 'No price' },
      ],
    });
    expect(res.status).toBe(400);
    expect(res.body).toMatchObject({ error: { code: 'price_required', details: { index: 1 } } });
    expect(await Slot.countDocuments({ session: sessionId })).toBe(0);
    expect(errorCode(await as(maria).post(`/tutor/sessions/${sessionId}/slots`, {
      slots: [{ startsAt: day(3, 9), endsAt: day(3, 10), capacity: 3, priceHoney: 2.5 }],
    }))).toBe('validation_failed');
  });

  it('open with their own title, description and price; the session shows the lowest', async () => {
    const res = await as(maria).post(`/tutor/sessions/${sessionId}/slots`, {
      slots: [
        { startsAt: day(2, 9), endsAt: day(2, 10), capacity: 3, topic: 'Basics', description: 'Variables and printing.', priceHoney: 40 },
        { startsAt: day(3, 9), endsAt: day(3, 11), capacity: 3, topic: 'Advanced', description: 'Classes and modules.', priceHoney: 75 },
      ],
    });
    expect(res.status, JSON.stringify(res.body)).toBe(201);
    [basics, advanced] = (res.body as { slots: SlotBody[] }).slots as [SlotBody, SlotBody];
    expect(basics).toMatchObject({ topic: 'Basics', description: 'Variables and printing.', priceHoney: 40 });
    expect(advanced).toMatchObject({ topic: 'Advanced', description: 'Classes and modules.', priceHoney: 75 });
    expect(await sessionPrice(sessionId)).toBe(40);
  });

  // The catalog's lookups need MongoDB 5 or later (as all of catalog.test.ts does).
  it('the session page lists each topic with its price, and the session at its lowest', async () => {
    const page = await as(ana).get(`/sessions/${sessionId}/slots`);
    expect(page.status, JSON.stringify(page.body)).toBe(200);
    expect((page.body as { slots: SlotBody[] }).slots.map((s) => [s.topic, s.description, s.priceHoney])).toEqual([
      ['Basics', 'Variables and printing.', 40],
      ['Advanced', 'Classes and modules.', 75],
    ]);
    expect((await as(ana).get(`/sessions/${sessionId}`)).body).toMatchObject({ session: { priceHoney: 40 } });
  });

  it('a learner is quoted, charged and booked at the topic’s price', async () => {
    const quote = await as(ana).get(`/bookings/quote?slotId=${advanced.id}`);
    expect(quote.body).toMatchObject({ priceHoney: 75, paidHoney: 75, balance: 500, balanceAfter: 425, slot: { priceHoney: 75 } });

    const booked = await as(ana).post('/bookings', { slotId: advanced.id, expectedPaidHoney: 75 });
    expect(booked.status, JSON.stringify(booked.body)).toBe(201);
    expect(booked.body).toMatchObject({ booking: { priceHoney: 75, paidHoney: 75 }, wallet: { balance: 425 } });
  });

  it('a new price is for later seats; the session follows the lowest open topic', async () => {
    const changed = await as(maria).patch(`/tutor/slots/${advanced.id}`, { priceHoney: 90, description: null });
    expect(changed.status, JSON.stringify(changed.body)).toBe(200);
    expect((changed.body as { slot: SlotBody }).slot).toMatchObject({ priceHoney: 90 });
    expect((changed.body as { slot: SlotBody }).slot.description).toBeUndefined();
    const mine = await as(ana).get('/bookings?when=upcoming');
    expect((mine.body as { items: { priceHoney: number }[] }).items[0]).toMatchObject({ priceHoney: 75 });

    expect((await as(maria).post(`/tutor/slots/${basics.id}/cancel`, {})).status).toBe(200);
    expect(await sessionPrice(sessionId)).toBe(90);
  });

  it('a slot opened before topics had prices keeps the session’s price', async () => {
    const legacy = await as(maria).post('/tutor/sessions', {
      categoryId,
      title: 'Java the old way',
      description: 'A session priced as a whole, as older apps made them.',
      skills: ['Java'],
      priceHoney: 60,
    });
    const legacyId = (legacy.body as { session: { id: string } }).session.id;
    // Straight into the database, as such slots are stored.
    const [old] = await Slot.create([
      { session: legacyId, tutor: (await TutoringSession.findById(legacyId).lean())!.tutor, startsAt: new Date(day(5, 9)), endsAt: new Date(day(5, 10)), capacity: 2 },
    ]);
    expect((await as(ana).get(`/bookings/quote?slotId=${String(old!._id)}`)).body).toMatchObject({ priceHoney: 60 });

    // An older app opens a topic without a price: it costs the session's.
    const fromOldApp = await as(maria).post(`/tutor/sessions/${legacyId}/slots`, { slots: [{ startsAt: day(6, 9), endsAt: day(6, 10), capacity: 2 }] });
    expect((fromOldApp.body as { slots: SlotBody[] }).slots[0]).toMatchObject({ priceHoney: 60 });

    // A cheaper topic lowers the session's price but not the old slot's.
    await as(maria).post(`/tutor/sessions/${legacyId}/slots`, { slots: [{ startsAt: day(7, 9), endsAt: day(7, 10), capacity: 2, priceHoney: 30 }] });
    expect(await sessionPrice(legacyId)).toBe(30);
    expect((await Slot.findById(old!._id).lean())!.priceHoney).toBe(60);
    expect((await as(ana).get(`/bookings/quote?slotId=${String(old!._id)}`)).body).toMatchObject({ priceHoney: 60 });
  });
});
