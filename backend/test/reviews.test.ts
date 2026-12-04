import { Types } from 'mongoose';
import request from 'supertest';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { withTransaction } from '../src/db/connect.js';
import { Booking } from '../src/models/booking.js';
import { MissionProgress } from '../src/models/mission-progress.js';
import { Mission } from '../src/models/mission.js';
import { Notification } from '../src/models/notification.js';
import { Review } from '../src/models/review.js';
import { Slot } from '../src/models/slot.js';
import { TutoringSession } from '../src/models/tutoring-session.js';
import { User } from '../src/models/user.js';
import { bookSlot, completeSlot } from '../src/modules/bookings/bookings.service.js';
import { createSession } from '../src/modules/tutor/sessions.service.js';
import { credit } from '../src/modules/wallet/wallet.service.js';
import { setupTestApp, type TestHarness } from './helpers/app.js';
import { bearer, createTestCategory, createTestTutor, createTestUser, loginAs, type ErrorBody } from './helpers/factories.js';

const HOUR = 3_600_000;

let t: TestHarness;
const id: Record<string, string> = {};
const token: Record<string, string> = {};
/** Each learner's booking, by name. */
const booking: Record<string, string> = {};
let calculus: string;
let doneSlot: string;

beforeAll(async () => {
  t = await setupTestApp();
  const categoryId = (await createTestCategory({ name: 'Math' }))._id;
  id['rosa'] = (await createTestTutor(t.deps, { username: 'r.rosa', fullName: 'Rosa Diaz', extra: { level: 3 } })).id;
  for (const [name, fullName] of [
    ['leo', 'Leo Cruz'],
    ['mia', 'Mia Lim'],
    ['ned', 'Ned Tan'],
    ['ola', 'Ola Reyes'],
  ] as const) {
    id[name] = (await createTestUser(t.deps, { username: `r.${name}`, fullName })).id;
    await withTransaction((session) => credit(session, { userId: id[name]!, type: 'topup', key: `test:r:${name}` }, 200));
  }
  for (const name of ['rosa', 'leo', 'mia', 'ned', 'ola']) token[name] = (await loginAs(t.app, `r.${name}`)).accessToken;

  calculus = (await createSession(t.deps, id['rosa'], { categoryId, title: 'Calculus', skills: [], priceHoney: 50, description: 'Limits.' })).id;
  doneSlot = await addSlot(1);
  const laterSlot = await addSlot(48);
  for (const name of ['leo', 'mia', 'ned']) booking[name] = (await bookSlot(t.deps, id[name]!, { slotId: oid(doneSlot) })).booking.id;
  booking['ola'] = (await bookSlot(t.deps, id['ola']!, { slotId: oid(laterSlot) })).booking.id;
});

afterAll(async () => {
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
const errorCode = (res: request.Response) => (res.body as ErrorBody).error?.code;
const oid = (value: string) => new Types.ObjectId(value);

async function addSlot(inHours: number) {
  const startsAt = new Date(t.clock.now().getTime() + inHours * HOUR);
  const [slot] = await Slot.create([
    { session: calculus, tutor: id['rosa'], startsAt, endsAt: new Date(startsAt.getTime() + HOUR), capacity: 5 },
  ]);
  return String(slot!._id);
}

const review = (who: string, body: object, of = who) => as(who).post(`/bookings/${booking[of]}/review`, body);
const sessionAverage = async () => (await TutoringSession.findById(calculus).lean())!;
const tutorAverage = async () => (await User.findById(id['rosa']).lean())!.tutorProfile!;
async function missionCount(who: string, key: string) {
  const mission = await Mission.findOne({ key }).lean();
  return (await MissionProgress.findOne({ user: id[who], mission: mission!._id }).lean())?.count ?? 0;
}

interface BookingBody {
  booking: { status: string; review: { id: string; rating: number; comment: string } | null; canReview: boolean };
}
interface ReviewsBody {
  items: { id: string; rating: number; comment: string; helpfulCount: number; learner: Record<string, unknown> }[];
  ratingAvg: number | null;
  ratingCount: number;
  hasMore: boolean;
}

// ---------------------------------------------------------------------------------------------

describe('ending a session', () => {
  it('gives XP and an attended session to each learner, and asks them for a review', async () => {
    await Slot.updateOne({ _id: doneSlot }, { $set: { status: 'live', liveStartedAt: t.clock.now() } });
    expect(await completeSlot(t.deps, { slotId: oid(doneSlot), tutorId: id['rosa'] })).toMatchObject({ completed: 3, earnedHoney: 150 });

    for (const name of ['leo', 'mia', 'ned']) {
      expect(await User.findById(id[name]).lean()).toMatchObject({ sessionsAttended: 1, xp: 20, level: 1 });
      expect(await Notification.findOne({ user: id[name], type: 'review.request' }).lean()).toMatchObject({
        title: 'How was Calculus?',
        data: { bookingId: booking[name], slotId: doneSlot },
      });
      expect(await missionCount(name, 'weekly-attend-2')).toBe(1);
    }
    expect(await User.findById(id['ola']).lean()).toMatchObject({ sessionsAttended: 0, xp: 0 });

    const rosa = (await User.findById(id['rosa']).lean())!;
    expect(rosa).toMatchObject({ xp: 30, level: 3, tutorProfile: { sessionsDone: 1 } });
    expect(await Notification.findOne({ user: id['rosa'], type: 'session.completed' }).lean()).toMatchObject({
      title: 'You earned 150 Honey',
      body: 'Calculus is done: 150 Honey is in your wallet, ready to cash out.',
    });
    expect(await Notification.countDocuments({ user: id['rosa'], type: 'booking.new' })).toBe(4);
    expect(await missionCount('rosa', 'weekly-teach-2')).toBe(1);

    const leos = (await as('leo').get(`/bookings/${booking['leo']}`)).body as BookingBody;
    expect(leos.booking).toMatchObject({ status: 'completed', review: null, canReview: true });
    const olas = (await as('ola').get(`/bookings/${booking['ola']}`)).body as BookingBody;
    expect(olas.booking).toMatchObject({ status: 'confirmed', review: null, canReview: false });
  });
});

describe('writing a review', () => {
  it('only the learner of a completed booking can review it', async () => {
    let res = await review('ola', { rating: 5 });
    expect(res.status).toBe(409);
    expect(errorCode(res)).toBe('booking_not_completed');

    res = await review('mia', { rating: 1 }, 'leo'); // Leo's booking
    expect(res.status).toBe(404);
    res = await as('rosa').post(`/bookings/${booking['leo']}/review`, { rating: 5 }); // the tutor
    expect(res.status).toBe(404);

    for (const body of [{}, { rating: 0 }, { rating: 6 }, { rating: 3.5 }, { rating: '5' }, { rating: 4, comment: 'x'.repeat(1001) }]) {
      expect((await review('leo', body)).status, JSON.stringify(body)).toBe(400);
    }
    expect(await Review.countDocuments()).toBe(0);
  });

  it('reviews once, and the session and tutor averages follow', async () => {
    const res = await review('leo', { rating: 5, comment: '  Clear and patient.  ' });
    expect(res.status, JSON.stringify(res.body)).toBe(201);
    expect(res.body).toMatchObject({
      review: {
        bookingId: booking['leo'],
        sessionId: calculus,
        tutorId: id['rosa'],
        learner: { id: id['leo'], fullName: 'Leo Cruz' },
        rating: 5,
        comment: 'Clear and patient.',
        helpfulCount: 0,
      },
    });

    const again = await review('leo', { rating: 1, comment: 'Changed my mind' });
    expect(again.status).toBe(409);
    expect(errorCode(again)).toBe('already_reviewed');

    expect(await sessionAverage()).toMatchObject({ ratingAvg: 5, ratingCount: 1 });
    expect(await tutorAverage()).toMatchObject({ ratingAvg: 5, ratingCount: 1 });
    expect(await Notification.findOne({ user: id['rosa'], type: 'review.new' }).lean()).toMatchObject({
      body: 'Leo Cruz gave Calculus 5 out of 5.',
    });
    expect(await missionCount('leo', 'weekly-review')).toBe(1);

    const leos = (await as('leo').get(`/bookings/${booking['leo']}`)).body as BookingBody;
    expect(leos.booking).toMatchObject({ review: { rating: 5, comment: 'Clear and patient.' }, canReview: false });
  });

  it('a review sent several times at once is saved once', async () => {
    const results = await Promise.all(Array.from({ length: 5 }, () => review('mia', { rating: 4 })));
    expect(results.map((r) => r.status).sort()).toEqual([201, 409, 409, 409, 409]);
    expect(results.filter((r) => r.status === 409).map(errorCode)).toEqual(Array(4).fill('already_reviewed'));
    expect(await Review.countDocuments({ booking: booking['mia'] })).toBe(1);
    expect(await sessionAverage()).toMatchObject({ ratingAvg: 4.5, ratingCount: 2 });
    expect(await tutorAverage()).toMatchObject({ ratingAvg: 4.5, ratingCount: 2 });
    expect(await missionCount('mia', 'weekly-review')).toBe(1);
  });

  it('keeps an exact running average', async () => {
    expect((await review('ned', { rating: 1 })).status).toBe(201);
    const session = await sessionAverage();
    expect(session.ratingCount).toBe(3);
    expect(session.ratingAvg).toBeCloseTo(10 / 3, 10);
    expect((await tutorAverage()).ratingAvg).toBeCloseTo(10 / 3, 10);
  });
});

describe('helpful votes', () => {
  const reviewOf = async (who: string) => String((await Review.findOne({ learner: id[who] }).lean())!._id);

  it('anyone else can mark a review helpful, and take it back', async () => {
    const leos = await reviewOf('leo');
    expect((await as('mia').post(`/reviews/${leos}/helpful`)).body).toEqual({ helpful: true, helpfulCount: 1 });
    expect((await as('mia').post(`/reviews/${leos}/helpful`)).body).toEqual({ helpful: false, helpfulCount: 0 });
    expect((await as('mia').post(`/reviews/${leos}/helpful`)).body).toEqual({ helpful: true, helpfulCount: 1 });
    expect((await as('ola').post(`/reviews/${leos}/helpful`)).body).toEqual({ helpful: true, helpfulCount: 2 });

    const own = await as('leo').post(`/reviews/${leos}/helpful`);
    expect(own.status).toBe(403);
    expect((await as('leo').post(`/reviews/${new Types.ObjectId().toHexString()}/helpful`)).status).toBe(404);
  });

  it('taps at once leave the count matching the voters', async () => {
    const mias = await reviewOf('mia');
    await Promise.all(Array.from({ length: 5 }, () => as('ned').post(`/reviews/${mias}/helpful`)));
    const row = (await Review.findById(mias).lean())!;
    expect(row.helpfulCount).toBe(row.helpful.length);
    expect(row.helpful.length).toBeLessThanOrEqual(1);
  });
});

describe("a session's reviews", () => {
  it('are public, newest first, with the average', async () => {
    const res = await request(t.app).get(`/api/v1/sessions/${calculus}/reviews`);
    expect(res.status).toBe(200);
    const body = res.body as ReviewsBody;
    expect(body.items.map((r) => r.rating)).toEqual([1, 4, 5]);
    expect(body).toMatchObject({ ratingAvg: 3.33, ratingCount: 3, hasMore: false });
    expect(body.items[2]!.learner).toMatchObject({ username: 'r.leo', fullName: 'Leo Cruz' });
    expect(body.items[2]!.learner).not.toHaveProperty('studentId');
    expect(body.items[0]!.comment).toBe('');
  });

  it('can be sorted by most helpful, and paged', async () => {
    const helpful = (await request(t.app).get(`/api/v1/sessions/${calculus}/reviews?sort=helpful`)).body as ReviewsBody;
    expect(helpful.items[0]).toMatchObject({ rating: 5, helpfulCount: 2 });

    const first = (await request(t.app).get(`/api/v1/sessions/${calculus}/reviews?limit=2`)).body as ReviewsBody;
    expect([first.items.length, first.hasMore]).toEqual([2, true]);
    const second = (await request(t.app).get(`/api/v1/sessions/${calculus}/reviews?limit=2&page=2`)).body as ReviewsBody;
    expect([second.items.map((r) => r.rating), second.hasMore]).toEqual([[5], false]);
  });

  it('are not found for a session that is gone', async () => {
    expect((await request(t.app).get(`/api/v1/sessions/${new Types.ObjectId().toHexString()}/reviews`)).status).toBe(404);
    await TutoringSession.updateOne({ _id: calculus }, { $set: { active: false } });
    expect((await request(t.app).get(`/api/v1/sessions/${calculus}/reviews`)).status).toBe(404);
    await TutoringSession.updateOne({ _id: calculus }, { $set: { active: true } });
  });
});

describe('a refund tells the learner', () => {
  it('says why and what came back', async () => {
    const res = await as('ola').post(`/bookings/${booking['ola']}/cancel`);
    expect(res.status, JSON.stringify(res.body)).toBe(200);
    // The learner cancelled herself: no notification needed.
    expect(await Notification.countDocuments({ user: id['ola'], type: 'booking.refunded' })).toBe(0);

    const slot = await addSlot(48);
    const { booking: b } = await bookSlot(t.deps, id['ola']!, { slotId: oid(slot) });
    const declined = await as('rosa').post(`/tutor/bookings/${b.id}/decline`, { reason: 'Moving this to next week' });
    expect(declined.status).toBe(200);
    expect(await Notification.findOne({ user: id['ola'], type: 'booking.refunded' }).lean()).toMatchObject({
      title: 'Booking declined',
      data: { bookingId: b.id },
    });
    const note = await Notification.findOne({ user: id['ola'], type: 'booking.refunded' }).lean();
    expect(note!.body).toMatch(/^The tutor can’t take you for Calculus \(.+\): Moving this to next week\./);
    expect(note!.body).toContain('50 Honey is back in your wallet.');
    expect(await Booking.findById(b.id).lean()).toMatchObject({ status: 'declined' });
  });
});
