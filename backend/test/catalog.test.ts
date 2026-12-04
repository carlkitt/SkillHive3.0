import { Types } from 'mongoose';
import request from 'supertest';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { Category } from '../src/models/category.js';
import { FeaturedTutor } from '../src/models/featured-tutor.js';
import { Slot } from '../src/models/slot.js';
import { TutoringSession } from '../src/models/tutoring-session.js';
import { User } from '../src/models/user.js';
import { createSession } from '../src/modules/tutor/sessions.service.js';
import { createSlots } from '../src/modules/tutor/slots.service.js';
import { setupTestApp, type TestHarness } from './helpers/app.js';
import { createTestCategory, createTestTutor, createTestUser, daysFromNow, type ErrorBody } from './helpers/factories.js';

let t: TestHarness;
const ids: Record<string, string> = {};

const get = (path: string) => request(t.app).get(`/api/v1${path}`); // no token: guests browse
const errorCode = (res: request.Response) => (res.body as ErrorBody).error.code;
interface Card {
  id: string;
  title: string;
  nextSlot: { startsAt: string; seatsLeft: number } | null;
  tutor: { fullName: string };
}
const titles = (res: request.Response, key = 'items') => (res.body as Record<string, Card[]>)[key]!.map((c) => c.title);

async function addSession(tutor: string, categoryId: string, title: string, skills: string[], priceHoney: number, description: string) {
  const view = await createSession(t.deps, tutor, { categoryId: new Types.ObjectId(categoryId), title, skills, priceHoney, description });
  return view.id;
}

async function addSlot(tutor: string, sessionId: string, days: number, hour: number, capacity: number, venue?: string) {
  const at = (h: number) => daysFromNow(t.clock.now(), days, h);
  const place = venue ? { mode: 'face_to_face' as const, venue } : { mode: 'online' as const };
  const [slot] = await createSlots(t.deps, tutor, new Types.ObjectId(sessionId), {
    slots: [{ startsAt: at(hour), endsAt: at(hour + 1), capacity, ...place }],
  });
  return slot!.id;
}

beforeAll(async () => {
  t = await setupTestApp();
  ids['programming'] = String((await createTestCategory({ name: 'Programming', sortOrder: 1 }))._id);
  ids['math'] = String((await createTestCategory({ name: 'Mathematics', sortOrder: 2 }))._id);
  ids['retired'] = String((await createTestCategory({ name: 'Retired', sortOrder: 3 }))._id);

  ids['maria'] = (
    await createTestTutor(t.deps, {
      username: 'cat.maria',
      fullName: 'Maria Santos',
      email: 'maria@example.com',
      extra: { level: 3, tutorProfile: { ratingAvg: 4.8, ratingCount: 98, sessionsDone: 210, gcash: { number: '09175550142', name: 'Maria Santos' } } },
    })
  ).id;
  ids['jorge'] = (
    await createTestTutor(t.deps, {
      username: 'cat.jorge',
      fullName: 'Jorge Mirano',
      extra: { tutorProfile: { ratingAvg: 4.5, ratingCount: 20, sessionsDone: 50, headline: 'Math tutor for engineering students' } },
    })
  ).id;
  ids['liza'] = (await createTestTutor(t.deps, { username: 'cat.liza', fullName: 'Liza Moreno', extra: { level: 3 } })).id;
  ids['learner'] = (await createTestUser(t.deps, { username: 'cat.learner', fullName: 'Ana Learner' })).id;

  const p = ids['programming'];
  ids['java'] = await addSession(ids['maria'], p, 'Java Fundamentals', ['Java', 'OOP'], 95, 'Variables, data types, loops and methods.');
  ids['sql'] = await addSession(ids['maria'], p, 'SQL and Database Development', ['SQL', 'MySQL'], 114, 'Queries, joins and design.');
  ids['cpp'] = await addSession(ids['jorge'], p, 'C++ Pointers', ['C++', 'Memory'], 57, 'Pointers and references without fear.');
  ids['calc'] = await addSession(ids['jorge'], ids['math'], 'Calculus I Review', ['Derivatives', 'Limits'], 76, 'Limits, derivatives and the chain rule.');
  ids['python'] = await addSession(ids['liza'], p, 'Python Basics', ['Python'], 50, 'Start programming with Python.');
  ids['old'] = await addSession(ids['maria'], p, 'Old Java Course', ['Java'], 10, 'An old course nobody should see.');
  ids['retiredSession'] = await addSession(ids['jorge'], ids['retired'], 'Retired Topic', ['Retired'], 10, 'Hidden with its category.');

  ids['javaSlot'] = await addSlot(ids['maria'], ids['java'], 1, 2, 3);
  ids['javaFull'] = await addSlot(ids['maria'], ids['java'], 2, 2, 2);
  ids['javaLater'] = await addSlot(ids['maria'], ids['java'], 3, 2, 4, 'Room 301, CCS Building');
  ids['javaCancelled'] = await addSlot(ids['maria'], ids['java'], 4, 2, 4);
  ids['calcSlot'] = await addSlot(ids['jorge'], ids['calc'], 1, 5, 2);
  await addSlot(ids['liza'], ids['python'], 1, 7, 5);

  await Slot.updateOne({ _id: ids['javaSlot'] }, { $set: { bookedCount: 1 } });
  await Slot.updateOne({ _id: ids['javaFull'] }, { $set: { bookedCount: 2 } });
  await Slot.updateOne({ _id: ids['javaCancelled'] }, { $set: { status: 'cancelled' } });

  // Reviews arrive in Phase 5; give SQL a rating so "recommended" order is fixed.
  await TutoringSession.updateOne({ _id: ids['sql'] }, { $set: { ratingAvg: 4.9, ratingCount: 12 } });

  // Hide things three ways: an inactive session, an inactive category, a deactivated tutor.
  await TutoringSession.updateOne({ _id: ids['old'] }, { $set: { active: false } });
  await Category.updateOne({ _id: ids['retired'] }, { $set: { active: false } });
  await User.updateOne({ _id: ids['liza'] }, { $set: { status: 'deactivated' } });
});

afterAll(async () => {
  await t.close();
});

describe('categories', () => {
  it('lists active categories in order with how many sessions each shows', async () => {
    const res = await get('/categories');
    expect(res.status).toBe(200);
    const list = (res.body as { categories: { name: string; sessionCount: number }[] }).categories;
    expect(list.map((c) => [c.name, c.sessionCount])).toEqual([
      ['Programming', 3],
      ['Mathematics', 1],
    ]);
  });

  it('lists a category’s sessions: bookable first, with the next open slot', async () => {
    const res = await get(`/categories/${ids['programming']}/sessions`);
    expect(res.status).toBe(200);
    expect(titles(res)).toEqual(['Java Fundamentals', 'SQL and Database Development', 'C++ Pointers']);
    const java = (res.body as { items: Card[] }).items[0]!;
    expect(java.nextSlot).toMatchObject({ startsAt: daysFromNow(t.clock.now(), 1, 2).toISOString(), seatsLeft: 2 });
    expect(java.tutor.fullName).toBe('Maria Santos');
  });

  it('sorts and pages', async () => {
    expect(titles(await get(`/categories/${ids['programming']}/sessions?sort=price_low`))).toEqual([
      'C++ Pointers',
      'Java Fundamentals',
      'SQL and Database Development',
    ]);
    const page1 = await get(`/categories/${ids['programming']}/sessions?sort=price_high&limit=2`);
    expect(page1.body).toMatchObject({ page: 1, hasMore: true });
    const page2 = await get(`/categories/${ids['programming']}/sessions?sort=price_high&limit=2&page=2`);
    expect(titles(page2)).toEqual(['C++ Pointers']);
    expect(page2.body).toMatchObject({ hasMore: false });
    expect(errorCode(await get(`/categories/${ids['programming']}/sessions?sort=random`))).toBe('validation_failed');
  });

  it('answers 404 for hidden or unknown categories', async () => {
    expect((await get(`/categories/${ids['retired']}/sessions`)).status).toBe(404);
    expect((await get('/categories/nope/sessions')).status).toBe(404);
  });
});

describe('session page', () => {
  it('shows the session with its tutor’s public profile only', async () => {
    const res = await get(`/sessions/${ids['java']}`);
    expect(res.status).toBe(200);
    expect(res.body).toMatchObject({
      session: {
        title: 'Java Fundamentals',
        description: 'Variables, data types, loops and methods.',
        priceHoney: 95,
        category: { name: 'Programming' },
        tutor: { fullName: 'Maria Santos', beeType: 'forager', tutor: { ratingAvg: 4.8, ratingCount: 98, sessionsDone: 210 } },
      },
    });
    expect(res.text).not.toMatch(/studentId|maria@example\.com|0917|gcash|wallet|searchText|passwordHash/);
  });

  it('lists upcoming slots with seats left, including full ones, but not cancelled ones', async () => {
    const res = await get(`/sessions/${ids['java']}/slots`);
    const slots = (res.body as { slots: { id: string; seatsLeft: number; full: boolean; mode: string; venue?: string }[] }).slots;
    expect(slots.map((s) => [s.id, s.seatsLeft, s.full, s.mode, s.venue])).toEqual([
      [ids['javaSlot'], 2, false, 'online', undefined],
      [ids['javaFull'], 0, true, 'online', undefined],
      [ids['javaLater'], 4, false, 'face_to_face', 'Room 301, CCS Building'],
    ]);
  });

  it('hides sessions that are off, in a hidden category, or by a deactivated tutor', async () => {
    for (const key of ['old', 'retiredSession', 'python']) {
      expect((await get(`/sessions/${ids[key]}`)).status, key).toBe(404);
      expect((await get(`/sessions/${ids[key]}/slots`)).status, key).toBe(404);
    }
  });
});

describe('tutor profiles', () => {
  it('show a tutor with their visible sessions', async () => {
    const res = await get(`/tutors/${ids['maria']}`);
    expect(res.status).toBe(200);
    expect((res.body as { tutor: { fullName: string } }).tutor.fullName).toBe('Maria Santos');
    expect(titles(res, 'sessions')).toEqual(['Java Fundamentals', 'SQL and Database Development']);
  });

  it('exist only for active tutors', async () => {
    expect((await get(`/tutors/${ids['learner']}`)).status).toBe(404);
    expect((await get(`/tutors/${ids['liza']}`)).status).toBe(404);
  });
});

describe('featured tutors', () => {
  const names = (res: request.Response) => (res.body as { tutors: { fullName: string }[] }).tutors.map((x) => x.fullName);

  it('are picked automatically by rating × sessions when the admin set none', async () => {
    const all = await get('/featured-tutors');
    expect(all.body).toMatchObject({ source: 'auto' });
    expect(names(all)).toEqual(['Maria Santos', 'Jorge Mirano']);
    expect(names(await get(`/featured-tutors?category=${ids['math']}`))).toEqual(['Jorge Mirano']);
  });

  it('follow the admin’s picks while they are in their window', async () => {
    const now = t.clock.now();
    await FeaturedTutor.create([
      { category: ids['programming'], tutor: ids['jorge'], sortOrder: 1 },
      { category: ids['programming'], tutor: ids['maria'], sortOrder: 2, endsAt: new Date(now.getTime() - 1000) }, // expired
      { category: ids['programming'], tutor: ids['liza'], sortOrder: 0 }, // deactivated: skipped
    ]);
    const res = await get(`/featured-tutors?category=${ids['programming']}`);
    expect(res.body).toMatchObject({ source: 'manual' });
    expect(names(res)).toEqual(['Jorge Mirano']);
    // Math has no picks: still automatic.
    expect((await get(`/featured-tutors?category=${ids['math']}`)).body).toMatchObject({ source: 'auto' });
  });
});

describe('search', () => {
  const find = (q: string, extra = '') => get(`/search?q=${encodeURIComponent(q)}${extra}`);

  it('finds sessions by title, part of a word, skill, and tutor', async () => {
    expect(titles(await find('java'), 'sessions')).toEqual(['Java Fundamentals']);
    expect(titles(await find('calc'), 'sessions')).toEqual(['Calculus I Review']);
    expect(titles(await find('mysql'), 'sessions')).toEqual(['SQL and Database Development']);
    expect(titles(await find('c++'), 'sessions')).toEqual(['C++ Pointers']);
    expect(titles(await find('Mirano'), 'sessions').sort()).toEqual(['C++ Pointers', 'Calculus I Review']);
  });

  it('needs every word to match, across fields', async () => {
    expect(titles(await find('java santos'), 'sessions')).toEqual(['Java Fundamentals']);
    expect(titles(await find('java mirano'), 'sessions')).toEqual([]);
  });

  it('ranks title hits above description hits', async () => {
    // "data" is in SQL's title (Database) and only in Java's description (data types).
    expect(titles(await find('data'), 'sessions')).toEqual(['SQL and Database Development', 'Java Fundamentals']);
  });

  it('finds tutors by name, headline and skill', async () => {
    const byName = await find('maria');
    expect((byName.body as { tutors: { fullName: string }[] }).tutors.map((x) => x.fullName)).toEqual(['Maria Santos']);
    const byHeadline = await find('engineering');
    expect((byHeadline.body as { tutors: { fullName: string }[] }).tutors.map((x) => x.fullName)).toEqual(['Jorge Mirano']);
  });

  it('never shows hidden sessions or deactivated tutors', async () => {
    const python = await find('python');
    expect(python.body).toEqual({ sessions: [], tutors: [] });
    expect(titles(await find('old java'), 'sessions')).toEqual([]);
    expect(titles(await find('retired'), 'sessions')).toEqual([]);
  });

  it('filters by category, treats input as text, and checks the query', async () => {
    expect(titles(await find('review', `&category=${ids['programming']}`), 'sessions')).toEqual([]);
    expect(titles(await find('review', `&category=${ids['math']}`), 'sessions')).toEqual(['Calculus I Review']);
    expect((await find('.*')).body).toEqual({ sessions: [], tutors: [] });
    expect(errorCode(await find('a'))).toBe('validation_failed');
    expect(errorCode(await find('java', '&category=nope'))).toBe('validation_failed');
  });
});
