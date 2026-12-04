import request from 'supertest';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { Slot } from '../src/models/slot.js';
import { User } from '../src/models/user.js';
import { seatLimitFor } from '../src/modules/tutor/rules.js';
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
let maria: string; // tutor, level 3 (up to 5 seats per slot)
let jorge: string; // another tutor, level 1 (up to 2 seats)
let learner: string;
let categoryId: string;
let javaId: string;
let sqlId: string;

beforeAll(async () => {
  t = await setupTestApp();
  categoryId = String((await createTestCategory({ name: 'Programming' }))._id);
  await createTestTutor(t.deps, { username: 'tt.maria', fullName: 'Maria Santos', extra: { level: 3 } });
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

describe('seats per slot: by level, and an online class fits one video call', () => {
  const ROOM = 'Room 301, CCS Building';
  let jorgeNow: string; // fresh tokens: the schedule test above moved the clock past the old ones
  let learnerNow: string;
  let cppId: string;
  let faceToFaceId: string; // 20 seats at level 8
  let onlineNineId: string; // 9 seats at level 8
  const setJorgeLevel = (level: number) => User.updateOne({ username: 'tt.jorge' }, { $set: { level } });
  const addCppSlot = (days: number, hour: number, capacity: number, venue?: string) =>
    as(jorgeNow).post(`/tutor/sessions/${cppId}/slots`, {
      slots: [
        { startsAt: day(days, hour), endsAt: day(days, hour + 1), capacity, ...(venue ? { mode: 'face_to_face', venue } : {}) },
      ],
    });
  const editSlot = (id: string, body: object) => as(jorgeNow).patch(`/tutor/slots/${id}`, body);
  const firstSlot = (res: request.Response) =>
    (res.body as { slots: { id: string; mode: string; venue?: string }[] }).slots[0]!;

  beforeAll(async () => {
    jorgeNow = (await loginAs(t.app, 'tt.jorge')).accessToken;
    learnerNow = (await loginAs(t.app, 'tt.learner')).accessToken;
    const res = await as(jorgeNow).post('/tutor/sessions', session({ title: 'C++ Classes' }));
    cppId = (res.body as { session: { id: string } }).session.id;
  });

  it('shows the tutor their limits and what the next level unlocks', async () => {
    const res = await as(jorgeNow).get('/tutor/limits');
    expect(res.status).toBe(200);
    expect(res.body).toMatchObject({
      seats: {
        level: 1,
        videoCallMaxPeople: 10,
        online: { maxSeats: 2, next: { level: 3, maxSeats: 5 } },
        faceToFace: { maxSeats: 2, next: { level: 3, maxSeats: 5 } },
      },
      seatTiers: [
        { fromLevel: 1, maxSeats: 2 },
        { fromLevel: 3, maxSeats: 5 },
        { fromLevel: 5, maxSeats: 10 },
        { fromLevel: 7, maxSeats: 20 },
      ],
      slot: { minMinutes: 15, maxMinutes: 240 },
    });
    expect((await as(learnerNow).get('/tutor/limits')).status).toBe(403);
  });

  it('a level 1 tutor opens up to 2 seats, and a batch asking for more saves nothing', async () => {
    const res = await as(jorgeNow).post(`/tutor/sessions/${cppId}/slots`, {
      slots: [
        { startsAt: day(10, 1), endsAt: day(10, 2), capacity: 2 },
        { startsAt: day(10, 3), endsAt: day(10, 4), capacity: 3 },
      ],
    });
    expect(res.status).toBe(400);
    expect((res.body as ErrorBody).error).toMatchObject({
      code: 'seats_above_level_limit',
      message: 'At level 1 you can open up to 2 seats per online slot. Reach level 3 to open up to 5.',
      details: { index: 1, mode: 'online', level: 1, maxSeats: 2, next: { level: 3, maxSeats: 5 } },
    });
    expect(await Slot.countDocuments({ session: cppId })).toBe(0);

    expect((await addCppSlot(10, 1, 2)).status).toBe(201);
  });

  it('face-to-face classes need a venue; online ones meet in the call', async () => {
    const noVenue = await as(jorgeNow).post(`/tutor/sessions/${cppId}/slots`, {
      slots: [{ startsAt: day(10, 3), endsAt: day(10, 4), capacity: 2, mode: 'face_to_face' }],
    });
    expect((noVenue.body as ErrorBody).error).toMatchObject({ code: 'validation_failed', details: [{ path: 'slots.0.venue' }] });

    const inPerson = await addCppSlot(10, 3, 2, ROOM);
    expect(inPerson.status).toBe(201);
    expect(firstSlot(inPerson)).toMatchObject({ mode: 'face_to_face', venue: ROOM, capacity: 2 });

    const online = await as(jorgeNow).post(`/tutor/sessions/${cppId}/slots`, {
      slots: [{ startsAt: day(10, 5), endsAt: day(10, 6), capacity: 1, venue: ROOM }],
    });
    expect(firstSlot(online).mode).toBe('online');
    expect(firstSlot(online)).not.toHaveProperty('venue');
  });

  it('an online slot takes at most 9 learners (10 in the call with the tutor); face to face can take more', async () => {
    await setJorgeLevel(4);
    expect((await addCppSlot(11, 1, 5)).status).toBe(201);
    expect(errorCode(await addCppSlot(11, 3, 6))).toBe('seats_above_level_limit');
    expect(errorCode(await addCppSlot(11, 3, 6, ROOM))).toBe('seats_above_level_limit');

    await setJorgeLevel(8);
    expect((await as(jorgeNow).get('/tutor/limits')).body).toMatchObject({
      seats: { level: 8, online: { maxSeats: 9, next: null }, faceToFace: { maxSeats: 20, next: null } },
    });
    const nine = await addCppSlot(11, 3, 9);
    expect(nine.status).toBe(201);
    onlineNineId = firstSlot(nine).id;

    const ten = await addCppSlot(11, 5, 10);
    expect(ten.status).toBe(400);
    expect((ten.body as ErrorBody).error).toMatchObject({
      code: 'seats_above_video_call_limit',
      message:
        'A video call holds up to 10 people including you, so an online slot can have up to 9 learners. ' +
        'A face-to-face class can have up to 20 at your level.',
      details: { mode: 'online', maxSeats: 9, videoCallMaxPeople: 10, faceToFaceMaxSeats: 20 },
    });

    const twenty = await addCppSlot(11, 5, 20, ROOM);
    expect(twenty.status).toBe(201);
    faceToFaceId = firstSlot(twenty).id;
    expect((await addCppSlot(11, 7, 21, ROOM)).body).toMatchObject({
      error: {
        code: 'seats_above_level_limit',
        message: 'At level 8 you can open up to 20 seats per face-to-face slot.',
        details: { mode: 'face_to_face', maxSeats: 20, next: null },
      },
    });
  });

  it('after the limit drops, a slot may keep or lower its seats but not grow past it', async () => {
    await setJorgeLevel(1);
    expect((await editSlot(faceToFaceId, { topic: 'Constructors' })).status).toBe(200);
    expect((await editSlot(faceToFaceId, { startsAt: day(12, 1), endsAt: day(12, 2) })).status).toBe(200);
    expect((await editSlot(faceToFaceId, { capacity: 10 })).body).toMatchObject({ slot: { capacity: 10 } });
    const grow = await editSlot(faceToFaceId, { capacity: 11 });
    expect((grow.body as ErrorBody).error).toMatchObject({
      code: 'seats_above_level_limit',
      details: { mode: 'face_to_face', maxSeats: 2 },
    });
    expect((grow.body as ErrorBody).error.details).not.toHaveProperty('index');
  });

  it('switches between online and face to face only within the limits and before anyone books', async () => {
    await setJorgeLevel(8);
    // 10 learners don't fit in one video call.
    expect(errorCode(await editSlot(faceToFaceId, { mode: 'online' }))).toBe('seats_above_video_call_limit');

    expect(errorCode(await editSlot(onlineNineId, { mode: 'face_to_face' }))).toBe('venue_required');
    const toRoom = await editSlot(onlineNineId, { mode: 'face_to_face', venue: 'Library Room B', capacity: 15 });
    expect(toRoom.body).toMatchObject({ slot: { mode: 'face_to_face', venue: 'Library Room B', capacity: 15 } });
    const backOnline = await editSlot(onlineNineId, { mode: 'online', capacity: 9 });
    expect(backOnline.body).toMatchObject({ slot: { mode: 'online', capacity: 9 } });
    expect((backOnline.body as { slot: object }).slot).not.toHaveProperty('venue');
    expect(await Slot.findById(onlineNineId).select({ venue: 1 }).lean()).not.toHaveProperty('venue');

    // Once booked, the class type is fixed, but the room can still change.
    await Slot.updateOne({ _id: faceToFaceId }, { $set: { bookedCount: 3 } });
    expect((await editSlot(faceToFaceId, { mode: 'online', capacity: 5 })).body).toMatchObject({
      error: {
        code: 'slot_has_bookings',
        message: 'Learners have already booked this as a face-to-face class, so that can’t change.',
      },
    });
    const newRoom = await editSlot(faceToFaceId, { venue: 'Room 302, CCS Building' });
    expect(newRoom.body).toMatchObject({ slot: { mode: 'face_to_face', venue: 'Room 302, CCS Building', seatsLeft: 7 } });
  });

  it('works out each limit from the level tiers and the call size', () => {
    const tiers = [
      { fromLevel: 1, maxSeats: 2 },
      { fromLevel: 3, maxSeats: 2 }, // adds nothing: skipped as "next"
      { fromLevel: 6, maxSeats: 8 },
      { fromLevel: 9, maxSeats: 12 },
    ];
    expect(seatLimitFor(tiers, 1, 10)).toEqual({
      level: 1,
      videoCallMaxPeople: 10,
      online: { maxSeats: 2, next: { level: 6, maxSeats: 8 } },
      faceToFace: { maxSeats: 2, next: { level: 6, maxSeats: 8 } },
    });
    expect(seatLimitFor(tiers, 6, 10)).toMatchObject({
      online: { maxSeats: 8, next: { level: 9, maxSeats: 9 } },
      faceToFace: { maxSeats: 8, next: { level: 9, maxSeats: 12 } },
    });
    expect(seatLimitFor(tiers, 30, 10)).toMatchObject({
      online: { maxSeats: 9, next: null },
      faceToFace: { maxSeats: 12, next: null },
    });
    // A 3-person call caps online classes at 2 learners, whatever the level.
    expect(seatLimitFor(tiers, 1, 3)).toMatchObject({
      online: { maxSeats: 2, next: null },
      faceToFace: { next: { level: 6 } },
    });
  });
});
