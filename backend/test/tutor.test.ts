import request from 'supertest';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { Slot } from '../src/models/slot.js';
import { setupTestApp, type TestHarness } from './helpers/app.js';
import {
  bearer,
  createTestCategory,
  createTestTutor,
  createTestUser,
  daysFromNow,
  loginAs,
  type ErrorBody,
} from './helpers/factories.js';

let t: TestHarness;
let maria: string; // tutor
let jorge: string; // another tutor
let learner: string;
let categoryId: string;
let javaId: string;
let sqlId: string;

beforeAll(async () => {
  t = await setupTestApp();
  categoryId = String((await createTestCategory({ name: 'Programming' }))._id);
  await createTestTutor(t.deps, { username: 'tt.maria', fullName: 'Maria Santos' });
  await createTestTutor(t.deps, { username: 'tt.jorge', fullName: 'Jorge Mirano' });
  await createTestUser(t.deps, { username: 'tt.learner' });
  maria = (await loginAs(t.app, 'tt.maria')).accessToken;
  jorge = (await loginAs(t.app, 'tt.jorge')).accessToken;
  learner = (await loginAs(t.app, 'tt.learner')).accessToken;
});

afterAll(async () => {
  await t.close();
});

const as = (token: string) => ({
  get: (path: string) => request(t.app).get(`/api/v1${path}`).set('Authorization', bearer(token)),
  post: (path: string, body: object = {}) => request(t.app).post(`/api/v1${path}`).set('Authorization', bearer(token)).send(body),
  patch: (path: string, body: object) => request(t.app).patch(`/api/v1${path}`).set('Authorization', bearer(token)).send(body),
});
const errorCode = (res: request.Response) => (res.body as ErrorBody).error.code;
const day = (days: number, hour: number, minute = 0) => daysFromNow(t.clock.now(), days, hour, minute).toISOString();

const session = (overrides: object = {}) => ({
  categoryId,
  title: 'Java Fundamentals',
  description: 'Variables, data types, loops and methods, with practice problems after every topic.',
  skills: ['Java', 'OOP', 'java'],
  priceHoney: 95,
  ...overrides,
});

describe('sessions', () => {
  it('are for tutors only', async () => {
    const res = await as(learner).post('/tutor/sessions', session());
    expect(res.status).toBe(403);
  });

  it('are created with a whole-Honey price and de-duplicated skills', async () => {
    const res = await as(maria).post('/tutor/sessions', session());
    expect(res.status, JSON.stringify(res.body)).toBe(201);
    expect(res.body).toMatchObject({
      session: { title: 'Java Fundamentals', priceHoney: 95, skills: ['Java', 'OOP'], active: true, upcomingSlotCount: 0, nextSlot: null },
    });
    javaId = (res.body as { session: { id: string } }).session.id;
    sqlId = ((await as(maria).post('/tutor/sessions', session({ title: 'SQL and Databases', priceHoney: 114 }))).body as {
      session: { id: string };
    }).session.id;
  });

  it('check their fields', async () => {
    const bad = await as(maria).post('/tutor/sessions', session({ priceHoney: 9.5, title: 'Hi', skills: [] }));
    expect(bad.status).toBe(400);
    const paths = new Set(((bad.body as ErrorBody).error.details as { path: string }[]).map((d) => d.path));
    expect([...paths].sort()).toEqual(['priceHoney', 'skills', 'title']);

    const unknownCategory = await as(maria).post('/tutor/sessions', session({ categoryId: '0123456789abcdef01234567' }));
    expect(errorCode(unknownCategory)).toBe('invalid_category');
    const hidden = await createTestCategory({ name: 'Retired', active: false });
    expect(errorCode(await as(maria).post('/tutor/sessions', session({ categoryId: String(hidden._id) })))).toBe('invalid_category');
  });

  it('can be edited and turned off by their tutor only', async () => {
    const edit = await as(maria).patch(`/tutor/sessions/${sqlId}`, { priceHoney: 120, active: false });
    expect(edit.status).toBe(200);
    expect(edit.body).toMatchObject({ session: { priceHoney: 120, active: false } });

    expect((await as(jorge).patch(`/tutor/sessions/${sqlId}`, { priceHoney: 1 })).status).toBe(404);
    expect((await as(maria).patch('/tutor/sessions/not-an-id', { priceHoney: 1 })).status).toBe(404);
    expect((await as(maria).patch(`/tutor/sessions/${sqlId}`, { tutor: 'someone' })).status).toBe(400);

    const mine = await as(maria).get('/tutor/sessions');
    expect((mine.body as { sessions: { id: string }[] }).sessions.map((s) => s.id).sort()).toEqual([javaId, sqlId].sort());
    expect((await as(jorge).get('/tutor/sessions')).body).toEqual({ sessions: [] });
  });
});

describe('slots', () => {
  it('open with real dates, soonest first', async () => {
    const res = await as(maria).post(`/tutor/sessions/${javaId}/slots`, {
      slots: [
        { startsAt: day(3, 9), endsAt: day(3, 10), capacity: 4 },
        { startsAt: day(1, 2), endsAt: day(1, 3), topic: 'Java data types', capacity: 3 },
      ],
    });
    expect(res.status, JSON.stringify(res.body)).toBe(201);
    const slots = (res.body as { slots: { startsAt: string; seatsLeft: number; topic?: string }[] }).slots;
    expect(slots.map((s) => s.startsAt)).toEqual([day(1, 2), day(3, 9)]);
    expect(slots[0]).toMatchObject({ topic: 'Java data types', seatsLeft: 3, full: false, status: 'scheduled' });
  });

  it('accept times with an offset and round them to the minute', async () => {
    const start = daysFromNow(t.clock.now(), 4, 1);
    const withOffset = new Date(start.getTime() + 30_500).toISOString().replace('Z', '+00:00');
    const res = await as(maria).post(`/tutor/sessions/${javaId}/slots`, {
      slots: [{ startsAt: withOffset, endsAt: day(4, 2), capacity: 1 }],
    });
    expect(res.status).toBe(201);
    expect((res.body as { slots: { startsAt: string }[] }).slots[0]!.startsAt).toBe(start.toISOString());
  });

  it('refuse impossible times', async () => {
    const post = (slot: object) => as(maria).post(`/tutor/sessions/${javaId}/slots`, { slots: [{ capacity: 2, ...slot }] });
    const past = new Date(t.clock.now().getTime() - 3_600_000).toISOString();
    expect(errorCode(await post({ startsAt: past, endsAt: day(1, 5) }))).toBe('invalid_slot_time');
    expect(errorCode(await post({ startsAt: day(5, 10), endsAt: day(5, 10, 10) }))).toBe('invalid_slot_time'); // 10 min
    expect(errorCode(await post({ startsAt: day(5, 10), endsAt: day(5, 15) }))).toBe('invalid_slot_time'); // 5 h
    expect(errorCode(await post({ startsAt: day(5, 10), endsAt: day(5, 9) }))).toBe('invalid_slot_time');
    expect(errorCode(await post({ startsAt: day(91, 10), endsAt: day(91, 11) }))).toBe('invalid_slot_time');
    expect(errorCode(await post({ startsAt: '2026-12-08T10:00:00', endsAt: '2026-12-08T11:00:00' }))).toBe('validation_failed');
    expect(errorCode(await post({ startsAt: day(5, 10), endsAt: day(5, 11), capacity: 0 }))).toBe('validation_failed');
  });

  it('never overlap another open slot of the same tutor, in any of their sessions', async () => {
    const sameSession = await as(maria).post(`/tutor/sessions/${javaId}/slots`, {
      slots: [{ startsAt: day(1, 2, 30), endsAt: day(1, 3, 30), capacity: 2 }],
    });
    expect(sameSession.status).toBe(409);
    expect(sameSession.body).toMatchObject({
      error: { code: 'slot_overlap', details: { index: 0, conflictingSlot: { startsAt: day(1, 2), endsAt: day(1, 3) } } },
    });

    await as(maria).patch(`/tutor/sessions/${sqlId}`, { active: true });
    const otherSession = await as(maria).post(`/tutor/sessions/${sqlId}/slots`, {
      slots: [{ startsAt: day(3, 8, 30), endsAt: day(3, 9, 30), capacity: 2 }],
    });
    expect(errorCode(otherSession)).toBe('slot_overlap');
  });

  it('may touch end to start, and other tutors may use the same time', async () => {
    const touching = await as(maria).post(`/tutor/sessions/${sqlId}/slots`, {
      slots: [{ startsAt: day(1, 3), endsAt: day(1, 4), capacity: 2 }],
    });
    expect(touching.status).toBe(201);

    const jorgeSession = await as(jorge).post('/tutor/sessions', session({ title: 'C++ Pointers' }));
    const jorgeId = (jorgeSession.body as { session: { id: string } }).session.id;
    const sameTime = await as(jorge).post(`/tutor/sessions/${jorgeId}/slots`, {
      slots: [{ startsAt: day(1, 2), endsAt: day(1, 3), capacity: 2 }],
    });
    expect(sameTime.status).toBe(201);
  });

  it('are created all or none', async () => {
    const before = await Slot.countDocuments();
    const inBatch = await as(maria).post(`/tutor/sessions/${javaId}/slots`, {
      slots: [
        { startsAt: day(6, 10), endsAt: day(6, 11), capacity: 2 },
        { startsAt: day(6, 10, 30), endsAt: day(6, 11, 30), capacity: 2 },
      ],
    });
    expect(inBatch.status).toBe(400);
    expect(errorCode(inBatch)).toBe('slots_overlap_each_other');

    const withExisting = await as(maria).post(`/tutor/sessions/${javaId}/slots`, {
      slots: [
        { startsAt: day(6, 10), endsAt: day(6, 11), capacity: 2 },
        { startsAt: day(1, 2), endsAt: day(1, 3), capacity: 2 },
      ],
    });
    expect(withExisting.status).toBe(409);
    expect(withExisting.body).toMatchObject({ error: { details: { index: 1 } } });
    expect(await Slot.countDocuments()).toBe(before);
  });

  it('can’t be double-booked by simultaneous requests: exactly one of five wins', async () => {
    const results = await Promise.all(
      Array.from({ length: 5 }, (_, i) =>
        as(maria).post(`/tutor/sessions/${i % 2 ? javaId : sqlId}/slots`, {
          slots: [{ startsAt: day(7, 10, i * 5), endsAt: day(7, 11), capacity: 2 }],
        }),
      ),
    );
    expect(results.map((r) => r.status).sort()).toEqual([201, 409, 409, 409, 409]);
    const start = daysFromNow(t.clock.now(), 7, 10);
    expect(await Slot.countDocuments({ startsAt: { $gte: start, $lt: new Date(start.getTime() + 3_600_000) } })).toBe(1);
  });

  it('only go on active sessions the tutor owns', async () => {
    await as(maria).patch(`/tutor/sessions/${sqlId}`, { active: false });
    const inactive = await as(maria).post(`/tutor/sessions/${sqlId}/slots`, { slots: [{ startsAt: day(8, 1), endsAt: day(8, 2), capacity: 1 }] });
    expect(errorCode(inactive)).toBe('session_inactive');
    const notMine = await as(jorge).post(`/tutor/sessions/${javaId}/slots`, { slots: [{ startsAt: day(8, 1), endsAt: day(8, 2), capacity: 1 }] });
    expect(notMine.status).toBe(404);
  });
});

describe('changing and cancelling slots', () => {
  // Maria's Java slot at that time (Jorge has one at day 1, 02:00 too).
  const slotAt = async (days: number, hour: number) =>
    String((await Slot.findOne({ startsAt: daysFromNow(t.clock.now(), days, hour), session: javaId }).lean())!._id);

  it('moves a slot nobody booked, re-checking overlap', async () => {
    const id = await slotAt(3, 9);
    const onto = await as(maria).patch(`/tutor/slots/${id}`, { startsAt: day(1, 2, 30), endsAt: day(1, 3, 30) });
    expect(errorCode(onto)).toBe('slot_overlap');

    const moved = await as(maria).patch(`/tutor/slots/${id}`, { startsAt: day(3, 12), endsAt: day(3, 13), topic: 'Loops' });
    expect(moved.status).toBe(200);
    expect(moved.body).toMatchObject({ slot: { startsAt: day(3, 12), endsAt: day(3, 13), topic: 'Loops' } });
    const cleared = await as(maria).patch(`/tutor/slots/${id}`, { topic: null });
    expect((cleared.body as { slot: { topic?: string } }).slot.topic).toBeUndefined();
  });

  it('keeps booked learners safe: no moving, and capacity never below seats taken', async () => {
    const id = await slotAt(1, 2);
    await Slot.updateOne({ _id: id }, { $set: { bookedCount: 2 } });

    expect(errorCode(await as(maria).patch(`/tutor/slots/${id}`, { startsAt: day(2, 2), endsAt: day(2, 3) }))).toBe('slot_has_bookings');
    expect(errorCode(await as(maria).patch(`/tutor/slots/${id}`, { capacity: 1 }))).toBe('capacity_below_booked');
    const grow = await as(maria).patch(`/tutor/slots/${id}`, { capacity: 5 });
    expect(grow.body).toMatchObject({ slot: { capacity: 5, seatsLeft: 3 } });

    expect(errorCode(await as(maria).post(`/tutor/slots/${id}/cancel`))).toBe('slot_has_bookings');
    expect((await as(jorge).patch(`/tutor/slots/${id}`, { capacity: 9 })).status).toBe(404);
  });

  it('cancelling frees the time', async () => {
    const id = await slotAt(3, 12);
    const res = await as(maria).post(`/tutor/slots/${id}/cancel`, { reason: 'Exam week' });
    expect(res.body).toMatchObject({ slot: { status: 'cancelled' } });
    expect(errorCode(await as(maria).post(`/tutor/slots/${id}/cancel`))).toBe('slot_not_cancellable');
    expect(errorCode(await as(maria).patch(`/tutor/slots/${id}`, { capacity: 3 }))).toBe('slot_not_editable');

    const reuse = await as(maria).post(`/tutor/sessions/${javaId}/slots`, { slots: [{ startsAt: day(3, 12), endsAt: day(3, 13), capacity: 2 }] });
    expect(reuse.status).toBe(201);
  });

  it('lists the tutor’s own schedule: upcoming soonest first, then past', async () => {
    const upcoming = await as(maria).get('/tutor/slots');
    const items = (upcoming.body as { items: { startsAt: string; session: { title: string } }[] }).items;
    expect(items.length).toBeGreaterThan(2);
    expect(items.map((s) => s.startsAt)).toEqual([...items.map((s) => s.startsAt)].sort());
    expect(items[0]!.session.title).toBe('Java Fundamentals');

    const past = await as(maria).get('/tutor/slots?when=past');
    expect((past.body as { items: { status: string }[] }).items.map((s) => s.status)).toContain('cancelled');

    t.clock.advanceDays(2); // day 1's slots are now over (and the access token has expired)
    const fresh = (await loginAs(t.app, 'tt.maria')).accessToken;
    const later = await as(fresh).get('/tutor/slots?when=past');
    expect((later.body as { items: unknown[] }).items.length).toBeGreaterThan((past.body as { items: unknown[] }).items.length);
  });
});
