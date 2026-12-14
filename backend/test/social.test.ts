import { Types } from 'mongoose';
import request from 'supertest';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { Category } from '../src/models/category.js';
import { Follow } from '../src/models/follow.js';
import { Notification } from '../src/models/notification.js';
import { Reaction } from '../src/models/reaction.js';
import { Slot } from '../src/models/slot.js';
import { TutoringSession } from '../src/models/tutoring-session.js';
import { User } from '../src/models/user.js';
import { createSession } from '../src/modules/tutor/sessions.service.js';
import { createSlots, createSlotsSchema } from '../src/modules/tutor/slots.service.js';
import { backfillPosts, FOLLOWER_NOTIFY_GAP_MS } from '../src/modules/social/feed.service.js';
import { setupTestApp, type TestHarness } from './helpers/app.js';
import { bearer, createTestCategory, createTestTutor, createTestUser, daysFromNow, loginAs, type ErrorBody } from './helpers/factories.js';

let t: TestHarness;
let categoryId: Types.ObjectId;
const id: Record<string, string> = {};
const token: Record<string, string> = {};

beforeAll(async () => {
  t = await setupTestApp();
  categoryId = (await createTestCategory({ name: 'Feed' }))._id;
  for (const [key, fullName] of [
    ['maria', 'Maria Santos'],
    ['jorge', 'Jorge Lim'],
    ['liza', 'Liza Moreno'],
  ] as const) {
    id[key] = (await createTestTutor(t.deps, { username: `s.${key}`, fullName, extra: { level: 3 } })).id;
  }
  for (const [key, fullName] of [
    ['ana', 'Ana Lim'],
    ['ben', 'Ben Cruz'],
    ['cara', 'Cara Reyes'],
    ['dino', 'Dino Tan'],
  ] as const) {
    id[key] = (await createTestUser(t.deps, { username: `s.${key}`, fullName })).id;
  }
  for (const key of Object.keys(id)) token[key] = (await loginAs(t.app, `s.${key}`)).accessToken;
});

afterAll(async () => {
  await t.close();
});

// ---------------------------------------------------------------------------------------------
// Helpers

const as = (who: string) => {
  const auth = bearer(token[who]!);
  const api = (path: string) => `/api/v1${path}`;
  return {
    get: (path: string) => request(t.app).get(api(path)).set('Authorization', auth),
    put: (path: string, body: object = {}) => request(t.app).put(api(path)).set('Authorization', auth).send(body),
    patch: (path: string, body: object = {}) => request(t.app).patch(api(path)).set('Authorization', auth).send(body),
    delete: (path: string) => request(t.app).delete(api(path)).set('Authorization', auth),
  };
};
const guest = (path: string) => request(t.app).get(`/api/v1${path}`);
const errorCode = (res: request.Response) => (res.body as ErrorBody).error?.code;
const oid = (value: string) => new Types.ObjectId(value);

let titleCounter = 0;
async function newSession(tutor: string, extra: { description?: string } = {}) {
  titleCounter += 1;
  const view = await createSession(t.deps, id[tutor]!, {
    categoryId,
    title: `Session number ${titleCounter}`,
    description: extra.description ?? 'A session written for the feed tests, long enough to pass.',
    skills: [],
    priceHoney: 20,
  });
  return view.id;
}

/** Each call opens times on days of its own, so a tutor's slots never overlap. */
let dayCounter = 0;
async function openTimes(tutor: string, sessionId: string, count = 1) {
  const now = t.clock.now();
  const slots = Array.from({ length: count }, () => {
    dayCounter += 1;
    return {
      startsAt: daysFromNow(now, dayCounter % 80 || 1, 1 + Math.floor(dayCounter / 80)).toISOString(),
      endsAt: daysFromNow(now, dayCounter % 80 || 1, 2 + Math.floor(dayCounter / 80)).toISOString(),
      capacity: 1,
    };
  });
  return createSlots(t.deps, id[tutor]!, oid(sessionId), createSlotsSchema.parse({ slots }));
}

interface FeedBody {
  items: {
    id: string;
    post: { kind: string; newTimes: number };
    following: boolean | null;
    openSlots: unknown[];
    moreOpenSlots: number;
    reactions: { total: number; mine: string | null; top: string[]; counts: Record<string, number> };
    description: string;
    descriptionTruncated: boolean;
    tutor: { id: string; followerCount: number };
    topReview: unknown;
  }[];
  nextCursor: string | null;
}

interface Reactions {
  total: number;
  mine: string | null;
  top: string[];
  counts: Record<string, number>;
}
interface FollowState {
  tutorId: string;
  following: boolean;
  notify: boolean;
  followerCount: number;
}
interface Reactors {
  items: { user: { fullName: string; studentId?: string }; kind: string }[];
  reactions: Reactions;
}

// Typed views of response bodies.
const feed = (res: request.Response) => res.body as FeedBody;
const follow = (res: request.Response) => (res.body as { follow: FollowState }).follow;
const reactions = (res: request.Response) => (res.body as { reactions: Reactions }).reactions;
const reactors = (res: request.Response) => res.body as Reactors;
const sessionPage = (res: request.Response) => (res.body as { session: { reactions: Reactions; following: boolean | null } }).session;
const tutorPage = (res: request.Response) => res.body as { following: boolean | null; tutor: { tutor: { followerCount: number } } };
const followingList = (res: request.Response) => (res.body as { items: { tutor: { id: string; fullName: string }; notify: boolean }[] }).items;

/** Every post in a tab, page by page. */
async function walkFeed(who: string | null, tab = 'all', limit = 20): Promise<FeedBody['items']> {
  const seen: FeedBody['items'] = [];
  let cursor: string | null = null;
  do {
    const path = `/feed?tab=${tab}&limit=${limit}${cursor ? `&cursor=${cursor}` : ''}`;
    const res = who ? await as(who).get(path) : await guest(path);
    expect(res.status, JSON.stringify(res.body)).toBe(200);
    const body = res.body as FeedBody;
    seen.push(...body.items);
    cursor = body.nextCursor;
  } while (cursor);
  return seen;
}

const postedNotifications = (who: string) => Notification.find({ user: id[who], type: 'tutor.posted' }).sort({ _id: 1 }).lean();
const followerCount = async (tutor: string) => (await User.findById(id[tutor]).lean())!.tutorProfile?.followerCount ?? 0;

// ---------------------------------------------------------------------------------------------

describe('following tutors', () => {
  it('follows once, tells the tutor once, and repeats change nothing', async () => {
    const first = await as('ana').put(`/tutors/${id['maria']}/follow`);
    expect(first.status).toBe(200);
    expect(follow(first)).toEqual({ tutorId: id['maria'], following: true, notify: true, followerCount: 1 });
    const again = await as('ana').put(`/tutors/${id['maria']}/follow`);
    expect(follow(again).followerCount).toBe(1);

    const told = await Notification.find({ user: id['maria'], type: 'tutor.followed' }).lean();
    expect(told).toHaveLength(1);
    expect(told[0]!.body).toBe('Ana Lim started following you.');
    expect(told[0]!.data).toEqual({ followerId: id['ana'] });
  });

  it('ten follows at once count as one', async () => {
    const results = await Promise.all(Array.from({ length: 10 }, () => as('ben').put(`/tutors/${id['jorge']}/follow`)));
    for (const res of results) expect(res.status, JSON.stringify(res.body)).toBe(200);
    expect(await Follow.countDocuments({ follower: id['ben'], tutor: id['jorge'] })).toBe(1);
    expect(await followerCount('jorge')).toBe(1);
    expect(await Notification.countDocuments({ user: id['jorge'], type: 'tutor.followed' })).toBe(1);
  });

  it('unfollowing and following again counts right and does not tell the tutor a second time', async () => {
    const off = await as('ben').delete(`/tutors/${id['jorge']}/follow`);
    expect(follow(off)).toMatchObject({ following: false, notify: false, followerCount: 0 });
    const offAgain = await as('ben').delete(`/tutors/${id['jorge']}/follow`);
    expect(follow(offAgain).followerCount).toBe(0);

    const back = await Promise.all(Array.from({ length: 5 }, () => as('ben').put(`/tutors/${id['jorge']}/follow`)));
    for (const res of back) expect(res.status).toBe(200);
    expect(await followerCount('jorge')).toBe(1);
    expect(await Notification.countDocuments({ user: id['jorge'], type: 'tutor.followed' })).toBe(1);
  });

  it('refuses yourself, someone who is not a tutor, and a deactivated tutor', async () => {
    const self = await as('maria').put(`/tutors/${id['maria']}/follow`);
    expect(self.status).toBe(400);
    expect(errorCode(self)).toBe('cannot_follow_self');
    expect((await as('ana').put(`/tutors/${id['ben']}/follow`)).status).toBe(404);
    const gone = await createTestTutor(t.deps, { username: 's.gone', status: 'deactivated' });
    expect((await as('ana').put(`/tutors/${gone.id}/follow`)).status).toBe(404);
    expect((await as('ana').put('/tutors/not-an-id/follow')).status).toBe(404);
  });

  it('mutes and unmutes without unfollowing, and lists the tutors I follow', async () => {
    await as('ana').put(`/tutors/${id['liza']}/follow`);
    const muted = await as('ana').patch(`/tutors/${id['liza']}/follow`, { notify: false });
    expect(follow(muted)).toMatchObject({ following: true, notify: false });

    const list = await as('ana').get('/me/following');
    expect(list.status).toBe(200);
    const entries = followingList(list);
    // Newest first.
    expect(entries.map((e) => [e.tutor.fullName, e.notify])).toEqual([
      ['Liza Moreno', false],
      ['Maria Santos', true],
    ]);

    const notFollowing = await as('cara').patch(`/tutors/${id['liza']}/follow`, { notify: false });
    expect(notFollowing.status).toBe(404);
    await as('ana').patch(`/tutors/${id['liza']}/follow`, { notify: true });
  });

  it('the tutor page says whether I follow, and how many do; guests and the tutor get null', async () => {
    const mine = await as('ana').get(`/tutors/${id['maria']}`);
    expect(tutorPage(mine).following).toBe(true);
    expect(tutorPage(mine).tutor.tutor.followerCount).toBe(1);
    expect(tutorPage(await as('cara').get(`/tutors/${id['maria']}`)).following).toBe(false);
    expect(tutorPage(await guest(`/tutors/${id['maria']}`)).following).toBeNull();
    expect(tutorPage(await as('maria').get(`/tutors/${id['maria']}`)).following).toBeNull();
  });
});

describe('reactions', () => {
  let sessionId: string;

  beforeAll(async () => {
    sessionId = await newSession('maria');
    await openTimes('maria', sessionId);
  });

  const counts = async () => (await TutoringSession.findById(sessionId).lean())!;

  it('sets, changes and removes one reaction per person, keeping the counts exact', async () => {
    const liked = await as('ana').put(`/sessions/${sessionId}/reaction`, { kind: 'like' });
    expect(liked.status).toBe(200);
    expect(reactions(liked)).toMatchObject({ total: 1, mine: 'like', top: ['like'] });

    const loved = await as('ana').put(`/sessions/${sessionId}/reaction`, { kind: 'love' });
    expect(reactions(loved)).toMatchObject({ total: 1, mine: 'love', top: ['love'] });
    expect(reactions(loved).counts).toMatchObject({ like: 0, love: 1 });

    await as('ben').put(`/sessions/${sessionId}/reaction`, { kind: 'wow' });
    await as('cara').put(`/sessions/${sessionId}/reaction`, { kind: 'love' });
    const doc = await counts();
    expect(doc.reactionTotal).toBe(3);
    expect(doc.reactions).toMatchObject({ like: 0, love: 2, wow: 1, haha: 0, sad: 0 });

    const removed = await as('ben').delete(`/sessions/${sessionId}/reaction`);
    expect(reactions(removed)).toMatchObject({ total: 2, mine: null, top: ['love'] });
    // Removing nothing changes nothing.
    expect(reactions(await as('ben').delete(`/sessions/${sessionId}/reaction`)).total).toBe(2);
  });

  it('switching back and forth many times at once still leaves exact counts', async () => {
    const kinds = ['like', 'love', 'haha', 'wow', 'sad'];
    await Promise.all(
      Array.from({ length: 15 }, (_, i) => as(['ana', 'ben', 'cara'][i % 3]!).put(`/sessions/${sessionId}/reaction`, { kind: kinds[i % 5] })),
    );
    const rows = await Reaction.find({ session: sessionId }).lean();
    const doc = await counts();
    expect(doc.reactionTotal).toBe(rows.length);
    for (const kind of kinds) {
      expect(doc.reactions?.[kind as keyof NonNullable<typeof doc.reactions>], kind).toBe(rows.filter((r) => r.kind === kind).length);
    }
  });

  it('refuses an unknown kind, your own session and a hidden session', async () => {
    const bad = await as('ana').put(`/sessions/${sessionId}/reaction`, { kind: 'angry' });
    expect(bad.status).toBe(400);
    const own = await as('maria').put(`/sessions/${sessionId}/reaction`, { kind: 'like' });
    expect(own.status).toBe(403);
    expect(errorCode(own)).toBe('own_session');

    const hidden = await newSession('jorge');
    await TutoringSession.updateOne({ _id: hidden }, { $set: { active: false } });
    expect((await as('ana').put(`/sessions/${hidden}/reaction`, { kind: 'like' })).status).toBe(404);
  });

  it('the session page gives counts to guests and "mine" only to the person signed in', async () => {
    await as('dino').put(`/sessions/${sessionId}/reaction`, { kind: 'haha' });
    const signedIn = await as('dino').get(`/sessions/${sessionId}`);
    expect(sessionPage(signedIn).reactions.mine).toBe('haha');
    expect(sessionPage(signedIn).following).toBe(false);
    const anon = await guest(`/sessions/${sessionId}`);
    expect(sessionPage(anon).reactions.mine).toBeNull();
    expect(sessionPage(anon).following).toBeNull();
    expect(sessionPage(anon).reactions.total).toBe(sessionPage(signedIn).reactions.total);
  });

  it('lists who reacted, by kind, to signed-in users', async () => {
    const all = await as('ana').get(`/sessions/${sessionId}/reactions`);
    expect(all.status).toBe(200);
    const people = reactors(all).items;
    expect(people.length).toBe(reactions(all).total);
    expect(people.every((p) => p.user.studentId === undefined)).toBe(true);

    const haha = await as('ana').get(`/sessions/${sessionId}/reactions?kind=haha`);
    expect(reactors(haha).items.map((p) => p.user.fullName)).toContain('Dino Tan');
    expect(reactors(haha).items.every((p) => p.kind === 'haha')).toBe(true);
    expect((await guest(`/sessions/${sessionId}/reactions`)).status).toBe(401);
  });
});

describe('the feed', () => {
  it('shows a session only once its first times open, then moves it up when more are added', async () => {
    const quiet = await newSession('liza');
    expect((await walkFeed('cara')).map((i) => i.id)).not.toContain(quiet);

    await openTimes('liza', quiet, 2);
    const [top] = feed(await as('cara').get('/feed?limit=1')).items;
    expect(top!.id).toBe(quiet);
    expect(top!.post).toMatchObject({ kind: 'new_session', newTimes: 2 });

    const other = await newSession('jorge');
    await openTimes('jorge', other);
    expect(feed(await as('cara').get('/feed?limit=1')).items[0]!.id).toBe(other);

    await openTimes('liza', quiet, 3);
    const [bumped] = feed(await as('cara').get('/feed?limit=1')).items;
    expect(bumped!.id).toBe(quiet);
    expect(bumped!.post).toMatchObject({ kind: 'new_times', newTimes: 3 });
    // 5 open times: 3 on the card, 2 counted.
    expect(bumped!.openSlots).toHaveLength(3);
    expect(bumped!.moreOpenSlots).toBe(2);
  });

  it('never shows an inactive session, a deactivated tutor or an inactive category', async () => {
    const inactive = await newSession('jorge');
    await openTimes('jorge', inactive);
    await TutoringSession.updateOne({ _id: inactive }, { $set: { active: false } });

    const otherCategory = await createTestCategory({ name: 'Closed hive' });
    const inClosed = await newSession('jorge');
    await TutoringSession.updateOne({ _id: inClosed }, { $set: { category: otherCategory._id } });
    await openTimes('jorge', inClosed);
    await Category.updateOne({ _id: otherCategory._id }, { $set: { active: false } });

    const leaving = await createTestTutor(t.deps, { username: 's.leaving', extra: { level: 3 } });
    id['leaving'] = leaving.id;
    const byLeaving = await newSession('leaving');
    await openTimes('leaving', byLeaving);
    await User.updateOne({ _id: leaving.id }, { $set: { status: 'deactivated' } });

    const ids = (await walkFeed(null, 'all', 3)).map((i) => i.id);
    expect(ids).not.toContain(inactive);
    expect(ids).not.toContain(inClosed);
    expect(ids).not.toContain(byLeaving);
  });

  it('pages by cursor without repeating or skipping a card while new posts arrive', async () => {
    const before = (await walkFeed('cara')).map((i) => i.id);
    const page1 = await as('cara').get('/feed?limit=2');
    const shown: string[] = feed(page1).items.map((i) => i.id);

    // Something new is posted while Cara reads page one.
    const fresh = await newSession('maria');
    await openTimes('maria', fresh);

    let cursor = feed(page1).nextCursor;
    while (cursor) {
      const res = await as('cara').get(`/feed?limit=2&cursor=${cursor}`);
      shown.push(...feed(res).items.map((i) => i.id));
      cursor = feed(res).nextCursor;
    }
    expect(shown).toEqual(before);
    expect(new Set(shown).size).toBe(shown.length);
    expect(shown).not.toContain(fresh);
    // Reloading from the top shows it first.
    expect(feed(await as('cara').get('/feed?limit=1')).items[0]!.id).toBe(fresh);

    const bad = await as('cara').get('/feed?cursor=bm90LWEtY3Vyc29y');
    expect(bad.status).toBe(400);
    expect(errorCode(bad)).toBe('invalid_cursor');
  });

  it('Following shows only followed tutors; guests are asked to log in', async () => {
    const following = await walkFeed('ana', 'following');
    expect(following.length).toBeGreaterThan(0);
    expect(new Set(following.map((i) => i.tutor.id))).toEqual(new Set([id['maria'], id['liza']]));
    expect(following.every((i) => i.following === true)).toBe(true);

    expect(await walkFeed('dino', 'following')).toEqual([]);
    const anon = await guest('/feed?tab=following');
    expect(anon.status).toBe(401);
  });

  it('marks follows and reactions for the signed-in viewer only, and nothing on your own posts', async () => {
    const forAna = await walkFeed('ana');
    expect(forAna.filter((i) => i.tutor.id === id['jorge']).every((i) => i.following === false)).toBe(true);
    expect(forAna.filter((i) => i.tutor.id === id['maria']).every((i) => i.following === true)).toBe(true);
    expect(forAna.some((i) => i.reactions.mine !== null)).toBe(true);

    const forGuest = await walkFeed(null);
    expect(forGuest.every((i) => i.following === null && i.reactions.mine === null)).toBe(true);
    const forMaria = await walkFeed('maria');
    expect(forMaria.filter((i) => i.tutor.id === id['maria']).every((i) => i.following === null)).toBe(true);
  });

  it('cuts a long description at a word, and says so', async () => {
    const full = `${'Recursion explained step by step with examples. '.repeat(12)}The end.`;
    const long = await newSession('jorge', { description: full });
    await openTimes('jorge', long);
    const [card] = feed(await as('cara').get('/feed?limit=1')).items;
    expect(card!.id).toBe(long);
    expect(card!.descriptionTruncated).toBe(true);
    expect(card!.description.length).toBeLessThanOrEqual(300);
    expect(card!.description.endsWith(' ')).toBe(false);
    // A whole-word prefix of the description: the next character is a space.
    expect(full.startsWith(card!.description)).toBe(true);
    expect(full[card!.description.length]).toBe(' ');
    // A short one comes whole.
    const short = feed(await as('cara').get('/feed?limit=20')).items.find((i) => i.tutor.id === id['liza']);
    expect(short!.descriptionTruncated).toBe(false);
  });
});

describe('telling followers about posts', () => {
  it('tells each follower once per post, never the muted or deactivated ones, at most every 6 hours per session', async () => {
    // Maria's followers: Ana (on), Cara (muted), Dino (deactivated).
    await as('cara').put(`/tutors/${id['maria']}/follow`, { notify: false });
    await as('dino').put(`/tutors/${id['maria']}/follow`);
    await User.updateOne({ _id: id['dino'] }, { $set: { status: 'deactivated' } });
    const anaBefore = (await postedNotifications('ana')).length;

    const session = await newSession('maria');
    await openTimes('maria', session, 2);
    const ana = await postedNotifications('ana');
    expect(ana).toHaveLength(anaBefore + 1);
    expect(ana.at(-1)!.body).toBe(`Maria Santos posted a new session: Session number ${titleCounter}`);
    expect(ana.at(-1)!.data).toEqual({ sessionId: session, tutorId: id['maria'] });
    expect(await postedNotifications('cara')).toHaveLength(0);
    expect(await postedNotifications('dino')).toHaveLength(0);

    // More times an hour later: the post moves up, but nobody is told again yet.
    t.clock.advanceMinutes(60);
    await openTimes('maria', session);
    expect(await postedNotifications('ana')).toHaveLength(anaBefore + 1);

    // After the gap, new times are news again.
    t.clock.advance(FOLLOWER_NOTIFY_GAP_MS);
    await openTimes('maria', session, 3);
    const later = await postedNotifications('ana');
    expect(later).toHaveLength(anaBefore + 2);
    expect(later.at(-1)!.body).toBe(`Maria Santos added 3 new times to Session number ${titleCounter}`);
    await User.updateOne({ _id: id['dino'] }, { $set: { status: 'active' } });
  });
});

describe('sessions from before the feed', () => {
  it('are posted at their newest slot, once, and nobody is told', async () => {
    const old = await TutoringSession.create({
      tutor: id['jorge'],
      category: categoryId,
      title: 'Imported from v1',
      priceHoney: 10,
    });
    const never = await TutoringSession.create({ tutor: id['jorge'], category: categoryId, title: 'Never scheduled', priceHoney: 10 });
    const startsAt = daysFromNow(t.clock.now(), 85, 3);
    const [slot] = await Slot.create([
      { session: old._id, tutor: id['jorge'], startsAt, endsAt: new Date(startsAt.getTime() + 3_600_000), capacity: 1 },
    ]);
    const notificationsBefore = await Notification.countDocuments({ type: 'tutor.posted' });

    expect(await backfillPosts()).toBe(1);
    const posted = await TutoringSession.findById(old._id).lean();
    expect(posted!.postedAt!.getTime()).toBe(slot!.createdAt.getTime());
    expect(posted!.post).toMatchObject({ kind: 'new_session', newTimes: 1 });
    expect((await TutoringSession.findById(never._id).lean())!.postedAt).toBeUndefined();
    expect(await backfillPosts()).toBe(0);
    expect(await Notification.countDocuments({ type: 'tutor.posted' })).toBe(notificationsBefore);
  });
});
