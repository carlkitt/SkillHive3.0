import { Types } from 'mongoose';
import request from 'supertest';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { withTransaction } from '../src/db/connect.js';
import { AuditLog } from '../src/models/audit-log.js';
import { Slot } from '../src/models/slot.js';
import { TutoringSession } from '../src/models/tutoring-session.js';
import { User } from '../src/models/user.js';
import { bookSlot, completeSlot } from '../src/modules/bookings/bookings.service.js';
import { createSession } from '../src/modules/tutor/sessions.service.js';
import { createSlots, createSlotsSchema } from '../src/modules/tutor/slots.service.js';
import { credit } from '../src/modules/wallet/wallet.service.js';
import { setupTestApp, type TestHarness } from './helpers/app.js';
import { bearer, createTestCategory, createTestTutor, createTestUser, daysFromNow, loginAs, type ErrorBody } from './helpers/factories.js';

const HOUR = 3_600_000;

let t: TestHarness;
let adminToken: string;
let calculus: string;
const id: Record<string, string> = {};
const token: Record<string, string> = {};
/** Each learner's review id, by name. */
const review: Record<string, string> = {};

beforeAll(async () => {
  t = await setupTestApp();
  const categoryId = (await createTestCategory({ name: 'Moderation' }))._id;
  // Rosa came over from v1 with ten ratings averaging 4.0, and none of the reviews behind them.
  id['rosa'] = (
    await createTestTutor(t.deps, {
      username: 'm.rosa',
      fullName: 'Rosa Diaz',
      extra: { level: 3, tutorProfile: { ratingAvg: 4, ratingCount: 10 } },
    })
  ).id;
  for (const [name, fullName] of [
    ['leo', 'Leo Cruz'],
    ['mia', 'Mia Lim'],
    ['ned', 'Ned Tan'],
  ] as const) {
    id[name] = (await createTestUser(t.deps, { username: `m.${name}`, fullName })).id;
    await withTransaction((session) => credit(session, { userId: id[name]!, type: 'topup', key: `test:m:${name}` }, 200));
  }
  for (const name of ['rosa', 'leo', 'mia', 'ned']) token[name] = (await loginAs(t.app, `m.${name}`)).accessToken;
  await createTestUser(t.deps, { username: 'm.admin', roles: ['admin'] });
  adminToken = (await loginAs(t.adminApp, 'm.admin')).accessToken;

  calculus = (
    await createSession(t.deps, id['rosa'], {
      categoryId,
      title: 'Calculus',
      description: 'Limits, derivatives and integrals, one step at a time.',
      skills: [],
      priceHoney: 50,
    })
  ).id;
  // The session's own imported baseline: two ratings averaging 4.0.
  await TutoringSession.updateOne({ _id: calculus }, { $set: { ratingAvg: 4, ratingCount: 2 } });

  // Later times put it in the feed; an earlier slot is booked, held and reviewed.
  const later = daysFromNow(t.clock.now(), 3, 9);
  await createSlots(
    t.deps,
    id['rosa'],
    oid(calculus),
    createSlotsSchema.parse({ slots: [{ startsAt: later.toISOString(), endsAt: new Date(later.getTime() + HOUR).toISOString(), capacity: 3 }] }),
  );
  const startsAt = new Date(t.clock.now().getTime() + HOUR);
  const [slot] = await Slot.create([{ session: calculus, tutor: id['rosa'], startsAt, endsAt: new Date(startsAt.getTime() + HOUR), capacity: 5 }]);
  const bookings: Record<string, string> = {};
  for (const name of ['leo', 'mia', 'ned']) bookings[name] = (await bookSlot(t.deps, id[name]!, { slotId: slot!._id })).booking.id;
  await Slot.updateOne({ _id: slot!._id }, { $set: { status: 'live', liveStartedAt: t.clock.now() } });
  await completeSlot(t.deps, { slotId: slot!._id, tutorId: id['rosa'] });

  for (const [name, body] of [
    ['leo', { rating: 5, comment: 'Clear and patient, the examples helped a lot.' }],
    ['mia', { rating: 1, comment: 'He is a fraud, do not book.' }],
    ['ned', { rating: 4 }],
  ] as const) {
    t.clock.advanceMinutes(1);
    const res = await as(name).post(`/bookings/${bookings[name]}/review`, body);
    expect(res.status, JSON.stringify(res.body)).toBe(201);
    review[name] = (res.body as ReviewBody).review.id;
  }
  // Mia's review is the most helpful one, so it would lead the feed card.
  for (const name of ['leo', 'ned']) expect(((await as(name).post(`/reviews/${review['mia']}/helpful`)).body as { helpful: boolean }).helpful).toBe(true);
});

afterAll(async () => {
  await t.close();
});

// ---------------------------------------------------------------------------------------------
// Helpers

function as(who: string) {
  const auth = bearer(token[who]!);
  return {
    get: (path: string) => request(t.app).get(`/api/v1${path}`).set('Authorization', auth),
    post: (path: string, body: object = {}) => request(t.app).post(`/api/v1${path}`).set('Authorization', auth).send(body),
  };
}
const admin = {
  get: (p: string) => request(t.adminApp).get(`/api/v1${p}`).set('Authorization', bearer(adminToken)),
  post: (p: string, body: object = {}) => request(t.adminApp).post(`/api/v1${p}`).set('Authorization', bearer(adminToken)).send(body),
};
const errorCode = (res: request.Response) => (res.body as ErrorBody).error?.code;
const adminList = (res: request.Response) => (res.body as { items: { id: string }[] }).items;

interface ReviewBody {
  review: { id: string; hidden?: boolean; hiddenReason?: string };
}
function oid(value: string) {
  return new Types.ObjectId(value);
}

async function ratings() {
  const session = (await TutoringSession.findById(calculus).lean())!;
  const tutor = (await User.findById(id['rosa']).lean())!.tutorProfile!;
  return { session: [session.ratingAvg, session.ratingCount], tutor: [tutor.ratingAvg, tutor.ratingCount] };
}
function expectRatings(actual: Awaited<ReturnType<typeof ratings>>, session: [number, number], tutor: [number, number]) {
  expect(actual.session[0]).toBeCloseTo(session[0], 6);
  expect(actual.session[1]).toBe(session[1]);
  expect(actual.tutor[0]).toBeCloseTo(tutor[0], 6);
  expect(actual.tutor[1]).toBe(tutor[1]);
}

const publicReviews = async () =>
  (await request(t.app).get(`/api/v1/sessions/${calculus}/reviews`)).body as { items: { id: string }[]; ratingAvg: number; ratingCount: number };
const feedCard = async () =>
  ((await request(t.app).get('/api/v1/feed')).body as { items: { id: string; topReview: { id: string } | null }[] }).items.find((i) => i.id === calculus)!;

const MIA_REASON = 'Personal attack, not about the session.';

// ---------------------------------------------------------------------------------------------

describe('before any review is hidden', () => {
  it('ratings include the imported baseline, and the most helpful review with words leads the feed card', async () => {
    // Session: 2 imported at 4.0 + 5, 1, 4 → 18 / 5. Tutor: 10 at 4.0 + 5, 1, 4 → 50 / 13.
    expectRatings(await ratings(), [18 / 5, 5], [50 / 13, 13]);
    expect((await feedCard()).topReview!.id).toBe(review['mia']);
    expect((await publicReviews()).items).toHaveLength(3);
  });
});

describe('hiding a review', () => {
  it('needs a reason, and only an admin on the admin listener can do it', async () => {
    expect((await admin.post(`/admin/reviews/${review['mia']}/hide`, { reason: 'no' })).status).toBe(400);
    const fromApp = await request(t.app)
      .post(`/api/v1/admin/reviews/${review['mia']}/hide`)
      .set('Authorization', bearer(adminToken))
      .send({ reason: MIA_REASON });
    expect(fromApp.status).toBe(404);
    expect((await admin.post(`/admin/reviews/${String(new Types.ObjectId())}/hide`, { reason: MIA_REASON })).status).toBe(404);
  });

  it('takes it out of every list and out of both averages, keeping the imported ratings', async () => {
    const res = await admin.post(`/admin/reviews/${review['mia']}/hide`, { reason: MIA_REASON });
    expect(res.status, JSON.stringify(res.body)).toBe(200);
    expect((res.body as ReviewBody).review).toMatchObject({
      id: review['mia'],
      rating: 1,
      hidden: true,
      hiddenReason: MIA_REASON,
      session: { id: calculus, title: 'Calculus' },
      tutor: { id: id['rosa'], fullName: 'Rosa Diaz' },
    });

    // Session: (18 − 1) / 4. Tutor: (50 − 1) / 12.
    expectRatings(await ratings(), [17 / 4, 4], [49 / 12, 12]);
    const list = await publicReviews();
    expect(list.items.map((r) => r.id)).toEqual([review['ned'], review['leo']]);
    expect([list.ratingAvg, list.ratingCount]).toEqual([4.25, 4]);
    // The feed card falls back to the next review with words (Leo's), not the newer one without (Ned's).
    expect((await feedCard()).topReview!.id).toBe(review['leo']);

    const audit = await AuditLog.findOne({ action: 'review.hidden' }).lean();
    expect(audit).toMatchObject({ target: { kind: 'review' }, details: { sessionId: calculus, rating: 1, reason: MIA_REASON } });
  });

  it('a hidden review cannot be marked helpful, and cannot be hidden twice', async () => {
    const helpful = await as('leo').post(`/reviews/${review['mia']}/helpful`);
    expect(helpful.status).toBe(404);
    const twice = await admin.post(`/admin/reviews/${review['mia']}/hide`, { reason: MIA_REASON });
    expect(twice.status).toBe(409);
    expect(errorCode(twice)).toBe('already_hidden');
    expectRatings(await ratings(), [17 / 4, 4], [49 / 12, 12]);
  });

  it('the admin list filters by hidden, session and tutor', async () => {
    const hidden = await admin.get('/admin/reviews?hidden=true');
    expect(adminList(hidden).map((r) => r.id)).toEqual([review['mia']]);
    const shown = await admin.get('/admin/reviews?hidden=false');
    expect(adminList(shown).map((r) => r.id)).toEqual([review['ned'], review['leo']]);
    const bySession = await admin.get(`/admin/reviews?session=${calculus}`);
    expect(adminList(bySession)).toHaveLength(3);
    const otherTutor = await admin.get(`/admin/reviews?tutor=${id['leo']}`);
    expect(adminList(otherTutor)).toEqual([]);
  });
});

describe('showing it again', () => {
  it('puts it back in the lists and the averages exactly as before', async () => {
    const res = await admin.post(`/admin/reviews/${review['mia']}/unhide`);
    expect(res.status).toBe(200);
    const shownAgain = (res.body as ReviewBody).review;
    expect(shownAgain).toMatchObject({ id: review['mia'], hidden: false });
    expect(shownAgain.hiddenReason).toBeUndefined();

    expectRatings(await ratings(), [18 / 5, 5], [50 / 13, 13]);
    expect((await publicReviews()).items).toHaveLength(3);
    expect((await feedCard()).topReview!.id).toBe(review['mia']);
    expect(await AuditLog.countDocuments({ action: 'review.unhidden' })).toBe(1);

    const twice = await admin.post(`/admin/reviews/${review['mia']}/unhide`);
    expect(twice.status).toBe(409);
    expect(errorCode(twice)).toBe('not_hidden');
  });
});
