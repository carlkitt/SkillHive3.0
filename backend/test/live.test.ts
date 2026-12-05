import { TokenVerifier, type ClaimGrants } from 'livekit-server-sdk';
import { Types } from 'mongoose';
import request from 'supertest';
import { afterAll, beforeAll, describe, expect, it, vi, type MockInstance } from 'vitest';
import { withTransaction } from '../src/db/connect.js';
import { AuditLog } from '../src/models/audit-log.js';
import { Booking } from '../src/models/booking.js';
import { HoneyTransaction } from '../src/models/honey-transaction.js';
import { Notification } from '../src/models/notification.js';
import { Slot } from '../src/models/slot.js';
import { autoCloseSlots, bookSlot } from '../src/modules/bookings/bookings.service.js';
import { roomNameFor } from '../src/modules/live/live.service.js';
import { createSession } from '../src/modules/tutor/sessions.service.js';
import { auditLedger, credit, getWallet } from '../src/modules/wallet/wallet.service.js';
import { setupTestApp, type TestHarness } from './helpers/app.js';
import { bearer, createTestCategory, createTestTutor, createTestUser, loginAs, type ErrorBody } from './helpers/factories.js';
import { fakeVideo, VIDEO_TEST_CREDENTIALS, type FakeVideoRooms } from './helpers/fake-video.js';

const MINUTE = 60_000;

let t: TestHarness;
let rooms: FakeVideoRooms;
let toUser: MockInstance<(userId: string, event: string, payload: unknown) => void>;
let toAdmins: MockInstance<(event: string, payload: unknown) => void>;
const id: Record<string, string> = {};
const token: Record<string, string> = {};
let java: string;
let adminToken: string;
/** The online slot that goes live in "going live", used by the tests after it. */
let online: { slotId: string; roomName: string; booked: Record<string, string> };

beforeAll(async () => {
  const fake = fakeVideo();
  rooms = fake.rooms;
  t = await setupTestApp({}, undefined, { video: fake.video });
  toUser = vi.spyOn(t.deps.realtime, 'toUser');
  toAdmins = vi.spyOn(t.deps.realtime, 'toAdmins');

  const categoryId = (await createTestCategory({ name: 'Programming' }))._id;
  id['maria'] = (await createTestTutor(t.deps, { username: 'l.maria', fullName: 'Maria Santos', extra: { level: 3 } })).id;
  id['jorge'] = (await createTestTutor(t.deps, { username: 'l.jorge', fullName: 'Jorge Mirano' })).id;
  for (const [name, fullName] of [
    ['ana', 'Ana Reyes'],
    ['ben', 'Ben Cruz'],
    ['cara', 'Cara Lim'],
    ['dan', 'Dan Tan'],
  ] as const) {
    id[name] = (await createTestUser(t.deps, { username: `l.${name}`, fullName })).id;
    await withTransaction((session) => credit(session, { userId: id[name]!, type: 'topup', key: `test:l:${name}` }, 1000));
  }
  for (const name of ['maria', 'jorge', 'ana', 'ben', 'cara', 'dan']) token[name] = (await loginAs(t.app, `l.${name}`)).accessToken;
  await createTestUser(t.deps, { username: 'l.admin', roles: ['admin'] });
  adminToken = (await loginAs(t.adminApp, 'l.admin')).accessToken;

  java = (await createSession(t.deps, id['maria'], { categoryId, title: 'Java Fundamentals', skills: [], priceHoney: 100, description: 'Loops.' })).id;
});

afterAll(async () => {
  toUser.mockRestore();
  toAdmins.mockRestore();
  await t.close();
});

// ---------------------------------------------------------------------------------------------
// Helpers

const as = (who: string) => {
  const auth = bearer(token[who]!);
  return {
    get: (path: string) => request(t.app).get(`/api/v1${path}`).set('Authorization', auth),
    post: (path: string, body: object = {}) => request(t.app).post(`/api/v1${path}`).set('Authorization', auth).send(body),
  };
};
const admin = {
  get: (path: string) => request(t.adminApp).get(`/api/v1${path}`).set('Authorization', bearer(adminToken)),
  post: (path: string, body: object = {}) => request(t.adminApp).post(`/api/v1${path}`).set('Authorization', bearer(adminToken)).send(body),
};
const errorCode = (res: request.Response) => (res.body as ErrorBody).error?.code;
const oid = (value: string) => new Types.ObjectId(value);
const minutesFromNow = (minutes: number) => new Date(t.clock.now().getTime() + minutes * MINUTE);

/** A slot straight into the database, `inMinutes` from now (negative: already started). */
async function addSlot(opts: { inMinutes: number; mode?: 'online' | 'face_to_face'; tutor?: string; lengthMinutes?: number }) {
  const startsAt = minutesFromNow(opts.inMinutes);
  const [slot] = await Slot.create([
    {
      session: java,
      tutor: id[opts.tutor ?? 'maria'],
      startsAt,
      endsAt: new Date(startsAt.getTime() + (opts.lengthMinutes ?? 60) * MINUTE),
      capacity: 5,
      mode: opts.mode ?? 'online',
      ...(opts.mode === 'face_to_face' ? { venue: 'Room 301, CCS Building' } : {}),
    },
  ]);
  return String(slot!._id);
}

async function book(slotId: string, ...learners: string[]) {
  const ids: Record<string, string> = {};
  for (const name of learners) ids[name] = (await bookSlot(t.deps, id[name]!, { slotId: oid(slotId) })).booking.id;
  return ids;
}

/** Starts a slot that opens within the next 15 minutes. */
async function goLive(slotId: string) {
  const res = await as('maria').post(`/slots/${slotId}/live/start`);
  expect(res.status, JSON.stringify(res.body)).toBe(200);
  return res.body as StartBody;
}

const verify = (jwt: string) => new TokenVerifier(VIDEO_TEST_CREDENTIALS.apiKey, VIDEO_TEST_CREDENTIALS.apiSecret).verify(jwt);
const usersSent = (event: string) => toUser.mock.calls.filter(([, name]) => name === event).map(([userId]) => userId);
const balanceOf = async (name: string) => (await getWallet(id[name]!)).balance;

interface CallBody {
  url: string;
  token: string;
  roomName: string;
  role: 'tutor' | 'learner';
  expiresAt: string;
}
interface StartBody {
  slot: { id: string; status: string; liveStartedAt?: string };
  call: CallBody | null;
}

// ---------------------------------------------------------------------------------------------

describe('going live', () => {
  it('opens 15 minutes before the start and closes at the end', async () => {
    const later = await addSlot({ inMinutes: 30 });
    const res = await as('maria').post(`/slots/${later}/live/start`);
    expect(res.status).toBe(409);
    const opensAt = new Date((await Slot.findById(later).lean())!.startsAt.getTime() - 15 * MINUTE).toISOString();
    expect(res.body).toMatchObject({ error: { code: 'too_early', details: { opensAt } } });

    const over = await addSlot({ inMinutes: -90 }); // ended half an hour ago, never started
    expect(errorCode(await as('maria').post(`/slots/${over}/live/start`))).toBe('slot_over');

    const late = await addSlot({ inMinutes: -40 }); // started 40 minutes ago: still fine
    expect((await goLive(late)).slot.status).toBe('live');
    expect(await Slot.countDocuments({ _id: { $in: [later, over] }, status: 'scheduled' })).toBe(2);
  });

  it('an online slot gets a room for VIDEO_CALL_MAX_PEOPLE, the tutor a token, the learners a heads-up', async () => {
    const slotId = await addSlot({ inMinutes: 10 });
    const booked = await book(slotId, 'ana', 'ben', 'cara');
    expect((await as('maria').post(`/tutor/bookings/${booked['cara']}/decline`, { reason: 'Wrong level for this class' })).status).toBe(200);
    toUser.mockClear();
    toAdmins.mockClear();
    rooms.created.length = 0;

    const body = await goLive(slotId);
    const roomName = roomNameFor(slotId);
    expect(body.slot).toMatchObject({ id: slotId, status: 'live', liveStartedAt: expect.any(String) as string });
    expect(body.call).toMatchObject({ url: VIDEO_TEST_CREDENTIALS.url, roomName, role: 'tutor' });
    expect(rooms.created).toEqual([{ name: roomName, maxParticipants: 10, emptyTimeoutSeconds: 900, departureTimeoutSeconds: 600 }]);
    expect(await Slot.findById(slotId).lean()).toMatchObject({ status: 'live', roomName });

    const claims = await verify(body.call!.token);
    expect(claims).toMatchObject({
      sub: id['maria'],
      name: 'Maria Santos',
      attributes: { role: 'tutor' },
      video: { room: roomName, roomJoin: true, canPublish: true, canSubscribe: true, canPublishData: true },
    });
    expect(claims.video!.canPublishSources).toEqual(['camera', 'microphone', 'screen_share', 'screen_share_audio']);
    expect(claims.video!.roomAdmin).toBeUndefined();
    expect(claims.roomConfig).toMatchObject({ maxParticipants: 10 });

    expect(usersSent('slot:live').sort()).toEqual([id['ana'], id['ben'], id['maria']].sort()); // not Cara: declined
    expect(toAdmins.mock.calls.filter(([event]) => event === 'slot:live')).toEqual([['slot:live', { slotId, mode: 'online' }]]);
    const notes = await Notification.find({ type: 'slot.live', 'data.slotId': slotId }).lean();
    expect(notes.map((n) => String(n.user)).sort()).toEqual([id['ana'], id['ben']].sort());
    expect(notes[0]).toMatchObject({ title: 'Maria Santos is live', body: 'Java Fundamentals has started. Join the call now.' });

    // A second tap: the same call, nobody told twice.
    const again = await goLive(slotId);
    expect(again.call).toMatchObject({ roomName, role: 'tutor' });
    expect(await Notification.countDocuments({ type: 'slot.live', 'data.slotId': slotId })).toBe(2);
    online = { slotId, roomName, booked };
  });

  it('only the slot’s own tutor can start it', async () => {
    const slotId = await addSlot({ inMinutes: 5 });
    expect((await as('jorge').post(`/slots/${slotId}/live/start`)).status).toBe(404);
    expect((await as('ana').post(`/slots/${slotId}/live/start`)).status).toBe(403); // not a tutor
    expect((await as('maria').post(`/slots/${new Types.ObjectId().toHexString()}/live/start`)).status).toBe(404);
    expect(await Slot.findById(slotId).lean()).toMatchObject({ status: 'scheduled' });
  });

  it('LiveKit unreachable: 503, and the slot stays scheduled', async () => {
    const slotId = await addSlot({ inMinutes: 5 });
    await book(slotId, 'dan');
    rooms.down = true;
    try {
      const res = await as('maria').post(`/slots/${slotId}/live/start`);
      expect(res.status).toBe(503);
      expect(errorCode(res)).toBe('video_unavailable');
    } finally {
      rooms.down = false;
    }
    expect(await Slot.findById(slotId).lean()).toMatchObject({ status: 'scheduled' });
    expect(await Notification.countDocuments({ type: 'slot.live', 'data.slotId': slotId })).toBe(0);
    expect((await goLive(slotId)).slot.status).toBe('live'); // back up: works
  });

  it('without LiveKit settings an online slot can’t go live; a face-to-face class still can', async () => {
    const video = t.deps.video;
    t.deps.video = null;
    try {
      const onlineSlot = await addSlot({ inMinutes: 5 });
      expect(errorCode(await as('maria').post(`/slots/${onlineSlot}/live/start`))).toBe('video_unavailable');
      const classroom = await addSlot({ inMinutes: 5, mode: 'face_to_face' });
      const res = await as('maria').post(`/slots/${classroom}/live/start`);
      expect(res.status).toBe(200);
      expect(res.body).toMatchObject({ slot: { status: 'live', mode: 'face_to_face' }, call: null });
    } finally {
      t.deps.video = video;
    }
  });
});

describe('joining the call', () => {
  it('a booked learner gets a learner token: camera and microphone, no screen sharing', async () => {
    const res = await as('ana').post(`/slots/${online.slotId}/live/token`);
    expect(res.status, JSON.stringify(res.body)).toBe(200);
    const { call } = res.body as { call: CallBody };
    expect(call).toMatchObject({ url: VIDEO_TEST_CREDENTIALS.url, roomName: online.roomName, role: 'learner' });
    expect(new Date(call.expiresAt).getTime() - t.clock.now().getTime()).toBeLessThanOrEqual(15 * MINUTE);

    const claims: ClaimGrants = await verify(call.token);
    expect(claims).toMatchObject({ sub: id['ana'], name: 'Ana Reyes', attributes: { role: 'learner' }, video: { room: online.roomName, roomJoin: true } });
    expect(claims.video!.canPublishSources).toEqual(['camera', 'microphone']);

    const tutors = (await as('maria').post(`/slots/${online.slotId}/live/token`)).body as { call: CallBody };
    expect(tutors.call.role).toBe('tutor');
  });

  it('anyone without a booking gets 403, whatever the slot’s state', async () => {
    for (const who of ['dan', 'cara', 'jorge']) {
      // Dan never booked, Cara was declined, Jorge is another tutor.
      const res = await as(who).post(`/slots/${online.slotId}/live/token`);
      expect(res.status, who).toBe(403);
      expect(errorCode(res)).toBe('not_booked');
    }
    const notLive = await addSlot({ inMinutes: 120 });
    expect((await as('dan').post(`/slots/${notLive}/live/token`)).status).toBe(403);
    expect((await as('dan').post(`/slots/${new Types.ObjectId().toHexString()}/live/token`)).status).toBe(404);
  });

  it('a token only while the slot is live, and only for a video call', async () => {
    const notYet = await addSlot({ inMinutes: 120 });
    await book(notYet, 'ben');
    let res = await as('ben').post(`/slots/${notYet}/live/token`);
    expect(res.status).toBe(409);
    expect(res.body).toMatchObject({ error: { code: 'slot_not_live', details: { status: 'scheduled' } } });
    expect((await as('maria').post(`/slots/${notYet}/live/token`)).status).toBe(409);

    const classroom = await addSlot({ inMinutes: 5, mode: 'face_to_face' });
    await book(classroom, 'ben');
    await goLive(classroom);
    res = await as('ben').post(`/slots/${classroom}/live/token`);
    expect(res.status).toBe(409);
    expect(res.body).toMatchObject({ error: { code: 'no_video_call', message: 'This class meets face to face at Room 301, CCS Building.' } });
    expect(await Notification.findOne({ type: 'slot.live', 'data.slotId': classroom }).lean()).toMatchObject({
      body: 'Java Fundamentals has started at Room 301, CCS Building.',
    });
  });
});

describe('ending', () => {
  it('the tutor ends it: held Honey goes to the tutor, the room closes, everyone is told', async () => {
    const before = await getWallet(id['maria']!);
    toUser.mockClear();
    toAdmins.mockClear();
    expect((await as('ana').post(`/slots/${online.slotId}/live/end`)).status).toBe(403); // learners can't
    expect((await as('jorge').post(`/slots/${online.slotId}/live/end`)).status).toBe(404); // nor other tutors

    const res = await as('maria').post(`/slots/${online.slotId}/live/end`);
    expect(res.status, JSON.stringify(res.body)).toBe(200);
    expect(res.body).toMatchObject({
      slot: { id: online.slotId, status: 'completed' },
      completed: 2,
      earnedHoney: 200,
      wallet: { balance: before.balance + 200, cashable: before.cashable + 200 },
    });
    expect(await Booking.find({ slot: online.slotId, status: 'completed' }).lean()).toEqual([
      expect.objectContaining({ escrow: 'released' }),
      expect.objectContaining({ escrow: 'released' }),
    ]);
    expect(await HoneyTransaction.countDocuments({ user: id['maria'], type: 'earning', 'ref.id': { $in: Object.values(online.booked).map(oid) } })).toBe(2);
    expect(rooms.deleted).toContain(online.roomName);
    expect(usersSent('slot:ended').sort()).toEqual([id['ana'], id['ben'], id['maria']].sort());
    expect(toAdmins.mock.calls.filter(([event]) => event === 'slot:ended')).toEqual([['slot:ended', { slotId: online.slotId }]]);

    expect(errorCode(await as('maria').post(`/slots/${online.slotId}/live/end`))).toBe('slot_not_live');
    // The call is over for everyone, learners included.
    const late = await as('ana').post(`/slots/${online.slotId}/live/token`);
    expect(late.body).toMatchObject({ error: { code: 'slot_not_live', details: { status: 'completed' } } });
  });

  it('a face-to-face class uses the same buttons, with no room', async () => {
    const classroom = await addSlot({ inMinutes: 5, mode: 'face_to_face' });
    await book(classroom, 'dan');
    rooms.created.length = 0;
    rooms.deleted.length = 0;
    await goLive(classroom);
    const res = await as('maria').post(`/slots/${classroom}/live/end`);
    expect(res.body).toMatchObject({ slot: { status: 'completed' }, completed: 1, earnedHoney: 100 });
    expect([rooms.created, rooms.deleted]).toEqual([[], []]);
  });

  it('a live slot nobody ends is completed by the job, and its room closed (Q3)', async () => {
    const slotId = await addSlot({ inMinutes: 5 });
    await book(slotId, 'ben');
    await goLive(slotId);
    // The tutor walked away: the slot ended 2 hours and a minute ago.
    await Slot.updateOne({ _id: slotId }, { $set: { startsAt: minutesFromNow(-181), endsAt: minutesFromNow(-121) } });
    rooms.deleted.length = 0;

    expect((await autoCloseSlots(t.deps)).completed).toBeGreaterThanOrEqual(1);
    expect(await Slot.findById(slotId).lean()).toMatchObject({ status: 'completed' });
    expect(await Booking.findOne({ slot: slotId }).lean()).toMatchObject({ status: 'completed', escrow: 'released' });
    expect(rooms.deleted).toContain(roomNameFor(slotId));
  });

  it('a face-to-face class the tutor never started is refunded (Q2)', async () => {
    const classroom = await addSlot({ inMinutes: 5, mode: 'face_to_face' });
    const { dan } = await book(classroom, 'dan');
    const before = await balanceOf('dan');
    await Slot.updateOne({ _id: classroom }, { $set: { startsAt: minutesFromNow(-70), endsAt: minutesFromNow(-10) } });

    await autoCloseSlots(t.deps);
    expect(await Slot.findById(classroom).lean()).toMatchObject({ status: 'cancelled' });
    expect(await Booking.findById(dan).lean()).toMatchObject({ status: 'cancelled', cancelledBy: 'system', escrow: 'refunded' });
    expect(await balanceOf('dan')).toBe(before + 100);
  });
});

describe('admin: live rooms', () => {
  interface LiveBody {
    sessions: {
      slot: { id: string; mode: string };
      session: { title: string };
      tutor: { fullName: string } | null;
      bookedCount: number;
      participants: { identity: string; name: string; role: string; joinedAt: string | null }[] | null;
      participantsError: boolean;
      overtime: boolean;
    }[];
    videoAvailable: boolean;
  }
  let call: string;
  let classroom: string;

  beforeAll(async () => {
    // Close what earlier tests left live, so the list holds only this block's slots.
    await Slot.updateMany({ status: 'live' }, { $set: { status: 'completed' } });
    call = await addSlot({ inMinutes: 5 });
    await book(call, 'ana', 'ben');
    await goLive(call);
    classroom = await addSlot({ inMinutes: 10, mode: 'face_to_face', lengthMinutes: 30 });
    await book(classroom, 'cara');
    await goLive(classroom);
    const joinedAt = new Date('2026-12-05T02:00:00Z');
    rooms.join(roomNameFor(call), { identity: id['maria']!, name: 'Maria Santos', joinedAt });
    rooms.join(roomNameFor(call), { identity: id['ana']!, name: 'Ana Reyes', joinedAt });
    rooms.join(roomNameFor(call), { identity: 'someone-else', name: 'Mystery', joinedAt: null });
  });

  it('lists every live session with who is on the call', async () => {
    const res = await admin.get('/admin/sessions/live');
    expect(res.status).toBe(200);
    const body = res.body as LiveBody;
    expect(body.videoAvailable).toBe(true);
    expect(body.sessions.map((s) => s.slot.id)).toEqual([call, classroom]);
    expect(body.sessions[0]).toMatchObject({
      session: { title: 'Java Fundamentals' },
      tutor: { fullName: 'Maria Santos' },
      bookedCount: 2,
      participantsError: false,
      overtime: false,
      participants: [
        { identity: id['maria'], name: 'Maria Santos', role: 'tutor', joinedAt: '2026-12-05T02:00:00.000Z' },
        { identity: id['ana'], name: 'Ana Reyes', role: 'learner' },
        { identity: 'someone-else', role: 'unknown', joinedAt: null },
      ],
    });
    expect(body.sessions[1]).toMatchObject({ slot: { mode: 'face_to_face' }, bookedCount: 1, participants: null, participantsError: false });

    rooms.down = true;
    try {
      const down = (await admin.get('/admin/sessions/live')).body as LiveBody;
      expect(down.sessions[0]).toMatchObject({ participants: null, participantsError: true });
    } finally {
      rooms.down = false;
    }
    expect((await request(t.app).get('/api/v1/admin/sessions/live').set('Authorization', bearer(token['ana']!))).status).toBe(404);
  });

  it('checks the request before ending anything', async () => {
    expect((await admin.post(`/admin/sessions/live/${call}/end`, { outcome: 'complete', reason: 'no' })).status).toBe(400);
    expect((await admin.post(`/admin/sessions/live/${call}/end`, { outcome: 'pause', reason: 'Tutor lost connection' })).status).toBe(400);
    expect((await admin.post(`/admin/sessions/live/${new Types.ObjectId().toHexString()}/end`, { outcome: 'complete', reason: 'Tutor lost connection' })).status).toBe(404);
    const scheduled = await addSlot({ inMinutes: 300 });
    expect(errorCode(await admin.post(`/admin/sessions/live/${scheduled}/end`, { outcome: 'refund', reason: 'Tutor lost connection' }))).toBe('slot_not_live');
    expect(await Slot.findById(call).lean()).toMatchObject({ status: 'live' });
  });

  it('ending with refunds gives every learner their Honey back, unpaid, and audited', async () => {
    const before = { ana: await balanceOf('ana'), ben: await balanceOf('ben'), maria: await balanceOf('maria') };
    rooms.deleted.length = 0;
    const res = await admin.post(`/admin/sessions/live/${call}/end`, { outcome: 'refund', reason: 'Reported misconduct.' });
    expect(res.status, JSON.stringify(res.body)).toBe(200);
    expect(res.body).toMatchObject({ slot: { status: 'cancelled' }, outcome: 'refund', completed: 0, refunded: 2, earnedHoney: 0 });

    expect(await balanceOf('ana')).toBe(before.ana + 100);
    expect(await balanceOf('ben')).toBe(before.ben + 100);
    expect(await balanceOf('maria')).toBe(before.maria);
    expect(await Booking.find({ slot: call }).lean()).toEqual([
      expect.objectContaining({ status: 'cancelled', cancelledBy: 'admin', escrow: 'refunded' }),
      expect.objectContaining({ status: 'cancelled', cancelledBy: 'admin', escrow: 'refunded' }),
    ]);
    expect(rooms.deleted).toEqual([roomNameFor(call)]);

    const refundNote = await Notification.findOne({ user: id['ana'], type: 'booking.refunded' }).sort({ _id: -1 }).lean();
    expect(refundNote!.body).toMatch(/^SkillHive stopped Java Fundamentals \(.+\): Reported misconduct\. 100 Honey is back in your wallet\.$/);
    expect(await Notification.findOne({ user: id['maria'], type: 'slot.ended_by_admin' }).lean()).toMatchObject({
      title: 'SkillHive stopped your session',
    });
    expect(await AuditLog.findOne({ action: 'live.ended_by_admin', 'target.id': oid(call) }).lean()).toMatchObject({
      actorRoles: ['admin'],
      details: { outcome: 'refund', reason: 'Reported misconduct.', refunded: 2, tutorId: id['maria'] },
    });
    expect((await auditLedger()).drift).toEqual([]);
  });

  it('ending as completed pays the tutor, as if they had ended it', async () => {
    const before = await balanceOf('maria');
    const res = await admin.post(`/admin/sessions/live/${classroom}/end`, { outcome: 'complete', reason: 'The tutor forgot to tap End' });
    expect(res.body).toMatchObject({ slot: { status: 'completed' }, outcome: 'complete', completed: 1, refunded: 0, earnedHoney: 100 });
    expect(await balanceOf('maria')).toBe(before + 100);
    expect(await AuditLog.findOne({ action: 'live.ended_by_admin', 'target.id': oid(classroom) }).lean()).toMatchObject({
      details: { outcome: 'complete', completed: 1, earnedHoney: 100 },
    });
    const note = await Notification.findOne({ user: id['maria'], type: 'slot.ended_by_admin', 'data.slotId': classroom }).lean();
    expect(note!.body).toMatch(/was ended by SkillHive: The tutor forgot to tap End\. It counts as completed and 100 Honey is in your wallet\.$/);

    expect(((await admin.get('/admin/sessions/live')).body as LiveBody).sessions).toEqual([]);
  });
});
