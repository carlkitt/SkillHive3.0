import { Types } from 'mongoose';
import request from 'supertest';
import { afterAll, beforeAll, describe, expect, it, vi, type MockInstance } from 'vitest';
import { withTransaction } from '../src/db/connect.js';
import { InventoryItem } from '../src/models/inventory-item.js';
import { Mission } from '../src/models/mission.js';
import { MissionProgress } from '../src/models/mission-progress.js';
import { Notification } from '../src/models/notification.js';
import { PointsEntry } from '../src/models/points-entry.js';
import { ShopItem } from '../src/models/shop-item.js';
import { Slot } from '../src/models/slot.js';
import { User } from '../src/models/user.js';
import { levelFor, levelProgress } from '../src/modules/gamification/levels.js';
import { DEFAULT_MISSIONS, ensureDefaultMissions, track } from '../src/modules/gamification/missions.service.js';
import { monthRange, periodEnd, periodKey, shiftDate, startOfLocalDay, weekStartDate } from '../src/modules/gamification/periods.js';
import { auditPoints, changePoints } from '../src/modules/gamification/points.service.js';
import { localDate } from '../src/modules/wallet/money.js';
import { setupTestApp, type TestHarness } from './helpers/app.js';
import { testConfig } from './helpers/config.js';
import { bearer, createTestTutor, createTestUser, loginAs, type ErrorBody } from './helpers/factories.js';

const LEVELS = [0, 150, 300, 600, 1000, 1500, 2100, 2800, 3600, 4500];

let t: TestHarness;
let events: MockInstance<(userId: string, event: string, payload: unknown) => void>;
const id: Record<string, string> = {};
const token: Record<string, string> = {};
const shop: Record<string, string> = {};

beforeAll(async () => {
  t = await setupTestApp();
  events = vi.spyOn(t.deps.realtime, 'toUser');
  const items = await ShopItem.create([
    { kind: 'border', name: 'Honeycomb Border', imagePath: 'shop/honeycomb.webp', pricePoints: 100, minLevel: 1, sortOrder: 1 },
    { kind: 'border', name: 'Amber Border', pricePoints: 100, minLevel: 1, sortOrder: 2 },
    { kind: 'badge', name: 'Golden Badge', pricePoints: 50, minLevel: 3, sortOrder: 1 },
    { kind: 'badge', name: 'Busy Bee Badge', pricePoints: 0, minLevel: 2, sortOrder: 2 },
    { kind: 'voucher', name: 'Study Buddy 30%', pricePoints: 40, minLevel: 1, voucher: { percentOff: 30, code: 'SB30' } },
    { kind: 'border', name: 'Retired Border', pricePoints: 10, minLevel: 1, active: false },
  ]);
  for (const item of items) shop[item.name] = String(item._id);
});

afterAll(async () => {
  events.mockRestore();
  await t.close();
});

// ---------------------------------------------------------------------------------------------
// Helpers

/** A user who has logged in (which counts toward today's login mission). */
async function member(name: string, opts: { tutor?: boolean; extra?: Record<string, unknown> } = {}) {
  const create = opts.tutor ? createTestTutor : createTestUser;
  id[name] = (await create(t.deps, { username: `g.${name}`, extra: opts.extra })).id;
  token[name] = (await loginAs(t.app, `g.${name}`)).accessToken;
  return id[name];
}

const as = (who: string) => {
  const auth = bearer(token[who]!);
  return {
    get: (path: string) => request(t.app).get(`/api/v1${path}`).set('Authorization', auth),
    post: (path: string, body: object = {}) => request(t.app).post(`/api/v1${path}`).set('Authorization', auth).send(body),
  };
};
const errorCode = (res: request.Response) => (res.body as ErrorBody).error?.code;

let keyCounter = 0;
function givePoints(userId: string, delta: number) {
  keyCounter += 1;
  return withTransaction((session) => changePoints(session, { userId, delta, reason: 'admin', key: `test:g:${keyCounter}` }));
}

const pointsOf = async (userId: string) => (await User.findById(userId).lean())!.points;
const sent = (event: string, userId?: string) =>
  events.mock.calls.filter(([to, name]) => name === event && (!userId || to === userId)).map(([, , payload]) => payload);

interface MissionBody {
  id: string;
  key: string;
  count: number;
  target: number;
  completed: boolean;
  claimed: boolean;
}
interface MissionsBody {
  progress: { level: number; xp: number; levelXp: number; nextLevelXp: number | null; points: number };
  claimable: number;
  missions: MissionBody[];
  streak: { days: number; today: boolean; week: boolean[] } | null;
}

async function missions(who: string) {
  const res = await as(who).get('/missions');
  expect(res.status).toBe(200);
  return res.body as MissionsBody;
}
async function mission(who: string, key: string) {
  return (await missions(who)).missions.find((m) => m.key === key);
}

// ---------------------------------------------------------------------------------------------

describe('periods on the Manila clock', () => {
  const tz = 'Asia/Manila';

  it('starts a day at local midnight and a week on Monday', () => {
    // 2026-12-04 is a Friday; Manila is UTC+8.
    expect(periodKey('daily', new Date('2026-12-03T15:59:00Z'), tz)).toBe('D2026-12-03');
    expect(periodKey('daily', new Date('2026-12-03T16:00:00Z'), tz)).toBe('D2026-12-04');
    expect(periodKey('weekly', new Date('2026-12-04T03:00:00Z'), tz)).toBe('W2026-11-30');
    expect(periodKey('weekly', new Date('2026-12-06T15:59:00Z'), tz)).toBe('W2026-11-30'); // Sunday 23:59
    expect(periodKey('weekly', new Date('2026-12-06T16:00:00Z'), tz)).toBe('W2026-12-07'); // Monday 00:00
    expect(periodKey('weekly', new Date('2026-12-31T17:00:00Z'), tz)).toBe('W2026-12-28'); // across the year
  });

  it('knows when a period resets', () => {
    const friday = new Date('2026-12-04T03:00:00Z');
    expect(periodEnd('daily', friday, tz).toISOString()).toBe('2026-12-04T16:00:00.000Z');
    expect(periodEnd('weekly', friday, tz).toISOString()).toBe('2026-12-06T16:00:00.000Z');
  });

  it('gives the calendar month for the Hive board', () => {
    expect(monthRange(new Date('2026-12-04T03:00:00Z'), tz)).toEqual({
      from: new Date('2026-11-30T16:00:00Z'),
      to: new Date('2026-12-31T16:00:00Z'),
    });
    expect(monthRange(new Date('2026-12-31T17:00:00Z'), tz)).toEqual({
      from: new Date('2026-12-31T16:00:00Z'),
      to: new Date('2027-01-31T16:00:00Z'),
    });
  });

  it('finds midnight on days when a time zone changes its clocks', () => {
    expect(startOfLocalDay('2026-03-08', 'America/New_York').toISOString()).toBe('2026-03-08T05:00:00.000Z');
    expect(startOfLocalDay('2026-03-09', 'America/New_York').toISOString()).toBe('2026-03-09T04:00:00.000Z');
  });
});

describe('levels', () => {
  it('follow XP thresholds and never go down', () => {
    expect([0, 149, 150, 340, 600, 4499, 4500, 99_999].map((xp) => levelFor(xp, LEVELS))).toEqual([1, 1, 2, 3, 4, 9, 10, 10]);
    expect(levelProgress(340, 1, LEVELS)).toEqual({ level: 3, xp: 340, levelXp: 300, nextLevelXp: 600, maxLevel: 10 });
    // An account imported at Level 4 with little XP keeps its level.
    expect(levelProgress(20, 4, LEVELS)).toMatchObject({ level: 4, levelXp: 600, nextLevelXp: 1000 });
    expect(levelProgress(5000, 10, LEVELS)).toMatchObject({ level: 10, nextLevelXp: null });
  });

  it('refuses thresholds that do not start at 0 and rise', () => {
    expect(() => testConfig({ LEVEL_XP: '10,200' })).toThrow(/LEVEL_XP/);
    expect(() => testConfig({ LEVEL_XP: '0,300,200' })).toThrow(/LEVEL_XP/);
    expect(testConfig({ LEVEL_XP: '0,100' }).business.levelXp).toEqual([0, 100]);
  });
});

describe('missions', () => {
  it('counts a login and pays the reward once', async () => {
    await member('kim');
    const overview = await missions('kim');
    expect(overview.progress).toMatchObject({ level: 1, xp: 0, levelXp: 0, nextLevelXp: 150, points: 0 });
    expect(overview.missions.map((m) => m.key)).toEqual(
      DEFAULT_MISSIONS.filter((m) => m.audience !== 'tutor')
        .sort((a, b) => a.period.localeCompare(b.period))
        .map((m) => m.key),
    );
    const login = overview.missions.find((m) => m.key === 'daily-login')!;
    expect(login).toMatchObject({ count: 1, target: 1, completed: true, claimed: false });
    expect(overview.claimable).toBe(1);
    expect(await Notification.countDocuments({ user: id['kim'], type: 'mission.completed' })).toBe(1);

    const claim = await as('kim').post(`/missions/${login.id}/claim`);
    expect(claim.status, JSON.stringify(claim.body)).toBe(200);
    expect(claim.body).toMatchObject({ mission: { key: 'daily-login', claimed: true }, points: 10, xp: 5, level: 1, levelUp: null });
    expect(sent('points:updated', id['kim'])).toContainEqual({ points: 10 });

    const again = await as('kim').post(`/missions/${login.id}/claim`);
    expect(again.status).toBe(409);
    expect(errorCode(again)).toBe('mission_already_claimed');

    // Logging in again the same day doesn't open it again.
    token['kim'] = (await loginAs(t.app, 'g.kim')).accessToken;
    expect(errorCode(await as('kim').post(`/missions/${login.id}/claim`))).toBe('mission_already_claimed');
    expect(await pointsOf(id['kim']!)).toBe(10);
    expect(await PointsEntry.find({ user: id['kim'] }).lean()).toEqual([
      expect.objectContaining({ delta: 10, reason: 'mission', balanceAfter: 10, note: 'Log in today' }),
    ]);
    expect((await missions('kim')).claimable).toBe(0);
  });

  it('pays once when the claim is sent many times at once', async () => {
    await member('pat');
    const login = (await mission('pat', 'daily-login'))!;
    const results = await Promise.all(Array.from({ length: 6 }, () => as('pat').post(`/missions/${login.id}/claim`)));
    expect(results.map((r) => r.status).sort()).toEqual([200, 409, 409, 409, 409, 409]);
    expect(await pointsOf(id['pat']!)).toBe(10);
    expect(await PointsEntry.countDocuments({ user: id['pat'] })).toBe(1);
    expect((await User.findById(id['pat']).lean())!.xp).toBe(5);
  });

  it('refuses a reward that is not earned yet, and says how far along it is', async () => {
    const book3 = (await mission('kim', 'weekly-book-3'))!;
    let res = await as('kim').post(`/missions/${book3.id}/claim`);
    expect(res.status).toBe(409);
    expect(res.body).toMatchObject({ error: { code: 'mission_not_complete', details: { count: 0, target: 3 } } });

    await track(t.deps, id['kim']!, 'booking_made');
    res = await as('kim').post(`/missions/${book3.id}/claim`);
    expect(res.body).toMatchObject({ error: { code: 'mission_not_complete', details: { count: 1, target: 3 } } });

    await track(t.deps, id['kim']!, 'booking_made', 3); // a 3-item cart checkout
    expect(await mission('kim', 'weekly-book-3')).toMatchObject({ count: 3, completed: true }); // shown capped at the target
    expect(await mission('kim', 'daily-book')).toMatchObject({ count: 1, completed: true });
    expect((await as('kim').post(`/missions/${book3.id}/claim`)).body).toMatchObject({ points: 60, xp: 45 });

    expect((await as('kim').post(`/missions/${new Types.ObjectId().toHexString()}/claim`)).status).toBe(404);
    expect((await as('kim').post('/missions/not-an-id/claim')).status).toBe(404);
  });

  it('shows the teaching mission to tutors only', async () => {
    await member('tess', { tutor: true });
    const teach = (await mission('tess', 'weekly-teach-2'))!;
    expect(teach).toMatchObject({ target: 2, completed: false });
    expect(await mission('kim', 'weekly-teach-2')).toBeUndefined();
    expect((await as('kim').post(`/missions/${teach.id}/claim`)).status).toBe(404);

    await track(t.deps, id['kim']!, 'session_taught', 2);
    expect(await MissionProgress.countDocuments({ user: id['kim'], mission: teach.id })).toBe(0);
  });

  it('ignores a switched-off mission, and keeps admin edits when defaults are re-added', async () => {
    await Mission.updateOne({ key: 'daily-message' }, { $set: { active: false, rewardPoints: 99 } });
    await track(t.deps, id['kim']!, 'message_sent');
    expect(await mission('kim', 'daily-message')).toBeUndefined();
    expect(await MissionProgress.countDocuments({ user: id['kim'] })).toBe(3); // login, book-3, daily-book

    await ensureDefaultMissions();
    expect(await Mission.findOne({ key: 'daily-message' }).lean()).toMatchObject({ active: false, rewardPoints: 99 });
    expect(await Mission.countDocuments()).toBe(DEFAULT_MISSIONS.length);
    await Mission.updateOne({ key: 'daily-message' }, { $set: { active: true, rewardPoints: 15 } });
  });

  it('a claim that crosses a level says so, with what it unlocked', async () => {
    await member('lev', { tutor: true, extra: { xp: 297, level: 2 } });
    const login = (await mission('lev', 'daily-login'))!;
    const res = await as('lev').post(`/missions/${login.id}/claim`);
    expect(res.body).toMatchObject({ xp: 302, level: 3, levelUp: { userId: id['lev'], from: 2, to: 3 } });
    expect((await User.findById(id['lev']).lean())!.level).toBe(3);

    expect(sent('level:up', id['lev'])).toEqual([{ from: 2, to: 3 }]);
    const note = await Notification.findOne({ user: id['lev'], type: 'level.up' }).lean();
    expect(note).toMatchObject({ title: 'Level 3!', data: { level: 3 } });
    expect(note!.body).toContain('Golden Badge'); // minLevel 3
    expect(note!.body).not.toContain('Busy Bee Badge'); // already open at Level 2
    expect(note!.body).toContain('up to 5 learners online and 5 face to face');
  });
});

describe('shop', () => {
  interface ShopBody {
    points: number;
    level: number;
    items: { id: string; name: string; locked: boolean; affordable: boolean; owned: boolean; imageUrl: string | null }[];
  }
  const listing = async (who: string) => (await as(who).get('/shop')).body as ShopBody;
  const itemIn = async (who: string, name: string) => (await listing(who)).items.find((i) => i.name === name);

  it('lists what is on sale and what you can buy', async () => {
    await member('sam');
    await givePoints(id['sam']!, 60);
    const body = await listing('sam');
    expect(body).toMatchObject({ points: 60, level: 1 });
    expect(body.items.map((i) => i.name)).not.toContain('Retired Border');
    expect(body.items.find((i) => i.name === 'Honeycomb Border')).toMatchObject({
      locked: false,
      affordable: false,
      owned: false,
      imageUrl: '/api/v1/files/shop/honeycomb.webp',
    });
    expect(body.items.find((i) => i.name === 'Golden Badge')).toMatchObject({ locked: true, affordable: true });
    expect(body.items.find((i) => i.name === 'Study Buddy 30%')).toMatchObject({ locked: false, affordable: true });
  });

  it('too few points: 402, and nothing changes', async () => {
    const res = await as('sam').post(`/shop/${shop['Honeycomb Border']}/buy`, { expectedPricePoints: 100 });
    expect(res.status).toBe(402);
    expect(res.body).toMatchObject({ error: { code: 'not_enough_points', details: { need: 40, points: 60 } } });
    expect(await pointsOf(id['sam']!)).toBe(60);
    expect(await InventoryItem.countDocuments({ owner: id['sam'] })).toBe(0);
    expect(await PointsEntry.countDocuments({ user: id['sam'], reason: 'shop' })).toBe(0);
  });

  it('level too low: 403, and nothing changes', async () => {
    const res = await as('sam').post(`/shop/${shop['Golden Badge']}/buy`);
    expect(res.status).toBe(403);
    expect(res.body).toMatchObject({ error: { code: 'level_too_low', details: { minLevel: 3, level: 1 } } });
    expect(await pointsOf(id['sam']!)).toBe(60);
    expect(await InventoryItem.countDocuments({ owner: id['sam'] })).toBe(0);
  });

  it('buys: points down, item in the inventory, one ledger line; a border is owned once', async () => {
    await givePoints(id['sam']!, 90);
    events.mockClear();
    const res = await as('sam').post(`/shop/${shop['Honeycomb Border']}/buy`, { expectedPricePoints: 100 });
    expect(res.status, JSON.stringify(res.body)).toBe(201);
    expect(res.body).toMatchObject({
      item: { kind: 'border', name: 'Honeycomb Border', shopItemId: shop['Honeycomb Border'], status: 'owned', equipped: false },
      points: 50,
    });
    expect(sent('points:updated', id['sam'])).toEqual([{ points: 50 }]);
    expect(await PointsEntry.findOne({ user: id['sam'], reason: 'shop' }).lean()).toMatchObject({
      delta: -100,
      balanceAfter: 50,
      note: 'Honeycomb Border',
    });
    expect(await itemIn('sam', 'Honeycomb Border')).toMatchObject({ owned: true });

    await givePoints(id['sam']!, 100);
    const again = await as('sam').post(`/shop/${shop['Honeycomb Border']}/buy`);
    expect(again.status).toBe(409);
    expect(errorCode(again)).toBe('already_owned');
    expect(await pointsOf(id['sam']!)).toBe(150);
  });

  it('refuses a stale price and an item no longer on sale', async () => {
    const stale = await as('sam').post(`/shop/${shop['Study Buddy 30%']}/buy`, { expectedPricePoints: 30 });
    expect(stale.body).toMatchObject({ error: { code: 'price_changed', details: { pricePoints: 40 } } });
    expect((await as('sam').post(`/shop/${shop['Retired Border']}/buy`)).status).toBe(404);
    expect((await as('sam').post(`/shop/${new Types.ObjectId().toHexString()}/buy`)).status).toBe(404);
    expect(await pointsOf(id['sam']!)).toBe(150);
  });

  it('sells vouchers more than once, and they wait in the inventory', async () => {
    for (let i = 0; i < 2; i++) expect((await as('sam').post(`/shop/${shop['Study Buddy 30%']}/buy`)).status).toBe(201);
    expect(await pointsOf(id['sam']!)).toBe(70);
    const inventory = (await as('sam').get('/inventory')).body as { borders: unknown[]; badges: unknown[]; vouchers: unknown[] };
    expect(inventory.borders).toHaveLength(1);
    expect(inventory.vouchers).toEqual([
      expect.objectContaining({ name: 'Study Buddy 30%', status: 'owned', voucher: { percentOff: 30, code: 'SB30' } }),
      expect.objectContaining({ name: 'Study Buddy 30%', status: 'owned' }),
    ]);
    expect(((await as('sam').get('/vouchers')).body as { vouchers: unknown[] }).vouchers).toHaveLength(2);
  });

  it('two taps on the same border buy it once', async () => {
    await member('quinn');
    await givePoints(id['quinn']!, 500);
    const results = await Promise.all(Array.from({ length: 5 }, () => as('quinn').post(`/shop/${shop['Amber Border']}/buy`)));
    expect(results.map((r) => r.status).sort()).toEqual([201, 409, 409, 409, 409]);
    expect(results.filter((r) => r.status === 409).map(errorCode)).toEqual(Array(4).fill('already_owned'));
    expect(await pointsOf(id['quinn']!)).toBe(400);
    expect(await InventoryItem.countDocuments({ owner: id['quinn'] })).toBe(1);
    expect(await PointsEntry.countDocuments({ user: id['quinn'], reason: 'shop' })).toBe(1);
  });

  it("buying at once can't spend more points than there are", async () => {
    await member('rio');
    await givePoints(id['rio']!, 100);
    const results = await Promise.all(Array.from({ length: 4 }, () => as('rio').post(`/shop/${shop['Study Buddy 30%']}/buy`)));
    expect(results.map((r) => r.status).sort()).toEqual([201, 201, 402, 402]);
    expect(await pointsOf(id['rio']!)).toBe(20);
    expect(await InventoryItem.countDocuments({ owner: id['rio'] })).toBe(2);
  });

  it('a free item at your level costs nothing and writes no points line', async () => {
    await User.updateOne({ _id: id['sam'] }, { $set: { level: 2 } });
    const res = await as('sam').post(`/shop/${shop['Busy Bee Badge']}/buy`);
    expect(res.status).toBe(201);
    expect(res.body).toMatchObject({ points: 70 });
    expect(await PointsEntry.countDocuments({ user: id['sam'], reason: 'shop' })).toBe(3); // border + 2 vouchers
  });

  it('wears a border and a badge, shown to everyone', async () => {
    const inventory = (await as('sam').get('/inventory')).body as Record<'borders' | 'badges' | 'vouchers', { id: string; name: string }[]>;
    const border = inventory.borders[0]!;
    const badge = inventory.badges[0]!;
    const voucher = inventory.vouchers[0]!;

    let res = await as('sam').post(`/inventory/${border.id}/equip`);
    expect(res.status).toBe(200);
    expect(res.body).toEqual({
      equipped: { border: { itemId: border.id, name: 'Honeycomb Border', imageUrl: '/api/v1/files/shop/honeycomb.webp' }, badge: null },
    });
    res = await as('sam').post(`/inventory/${badge.id}/equip`);
    expect(res.body).toMatchObject({ equipped: { border: { name: 'Honeycomb Border' }, badge: { itemId: badge.id, name: 'Busy Bee Badge', imageUrl: null } } });

    const after = (await as('sam').get('/inventory')).body as Record<'borders' | 'badges', { equipped: boolean }[]>;
    expect([after.borders[0]!.equipped, after.badges[0]!.equipped]).toEqual([true, true]);

    // Everyone sees it on the hexagon avatar.
    const lookup = await as('kim').get('/users/lookup?q=g.sam');
    expect((lookup.body as { users: unknown[] }).users[0]).toMatchObject({
      equipped: { border: { name: 'Honeycomb Border' }, badge: { name: 'Busy Bee Badge' } },
    });

    expect(errorCode(await as('sam').post(`/inventory/${voucher.id}/equip`))).toBe('not_equippable');
    expect((await as('kim').post(`/inventory/${border.id}/equip`)).status).toBe(404); // not hers

    res = await as('sam').post('/inventory/unequip', { kind: 'border' });
    expect(res.body).toMatchObject({ equipped: { border: null, badge: { name: 'Busy Bee Badge' } } });
    expect((await as('sam').post('/inventory/unequip', { kind: 'voucher' })).status).toBe(400);
  });
});

describe('points history', () => {
  it('lists every movement, newest first, and matches the balance', async () => {
    const res = await as('sam').get('/points/history?limit=2');
    expect(res.status).toBe(200);
    expect(res.body).toMatchObject({
      points: 70,
      page: 1,
      hasMore: true,
      items: [
        { delta: -40, reason: 'shop', note: 'Study Buddy 30%', balanceAfter: 70 },
        { delta: -40, reason: 'shop', balanceAfter: 110 },
      ],
    });
    const all = ((await as('sam').get('/points/history?limit=50')).body as { items: { delta: number }[] }).items;
    expect(all.reduce((sum, e) => sum + e.delta, 0)).toBe(70);
    expect(await auditPoints()).toEqual([]);
  });
});

describe('leaderboard', () => {
  interface BoardBody {
    period: { from: string; to: string } | null;
    entries: { rank: number; user: { id: string; username: string; equipped: unknown }; value: number }[];
    me: { rank: number | null; value: number; inBoard: boolean };
    colleges: string[];
  }
  const board = async (who: string, query: string) => {
    const res = await as(who).get(`/leaderboard?college=cea&${query}`);
    expect(res.status, JSON.stringify(res.body)).toBe(200);
    return res.body as BoardBody;
  };
  const ranking = (body: BoardBody) => body.entries.map((e) => [e.user.username, e.rank, e.value]);

  beforeAll(async () => {
    const cea = (extra: Record<string, unknown> = {}) => ({ extra: { college: 'CEA', ...extra } });
    await member('ada', cea());
    await member('ben', cea({ sessionsAttended: 4 }));
    await member('cy', cea({ sessionsAttended: 4 }));
    await member('dee', cea({ sessionsAttended: 1 }));
    await member('t1', { tutor: true, ...cea({ tutorProfile: { ratingAvg: 4.8, ratingCount: 10, sessionsDone: 5 } }) });
    await member('t2', { tutor: true, ...cea({ tutorProfile: { ratingAvg: 4.8, ratingCount: 3, sessionsDone: 9 } }) });
    await createTestUser(t.deps, { username: 'g.gone', status: 'deactivated', extra: { college: 'CEA' } }).then(({ id: gone }) => givePoints(gone, 900));

    await givePoints(id['ada']!, 300);
    await givePoints(id['ada']!, -100); // spending doesn't lower a rank
    await givePoints(id['ben']!, 200);
    await givePoints(id['cy']!, 200);
    await givePoints(id['t1']!, 1000);
    // Dee earned hers last month: Hall of Fame only.
    await givePoints(id['dee']!, 500);
    const lastMonth = new Date(monthRange(t.clock.now(), t.config.timezone).from.getTime() - 86_400_000);
    await PointsEntry.collection.updateOne({ user: new Types.ObjectId(id['dee']) }, { $set: { createdAt: lastMonth } });
  });

  it('Hive: points earned this month, Students only, ties share a rank', async () => {
    const body = await board('cy', 'board=hive&role=learner&sort=points');
    // Ben and Cy tie: same rank, then a fixed order (Ben signed up first).
    expect(ranking(body)).toEqual([
      ['g.ada', 1, 300],
      ['g.ben', 2, 200],
      ['g.cy', 2, 200],
    ]);
    expect(body.me).toEqual({ rank: 2, value: 200, inBoard: true });
    const month = monthRange(t.clock.now(), t.config.timezone);
    expect(body.period).toEqual({ from: month.from.toISOString(), to: month.to.toISOString() });
    expect(body.colleges).toEqual(expect.arrayContaining(['CCS', 'CEA']));
    expect(body.entries[0]!.user).toHaveProperty('equipped');
    expect(body.entries[0]!.user).not.toHaveProperty('points');
  });

  it('Hall of Fame: all-time points and sessions', async () => {
    const points = await board('dee', 'board=hall&role=learner&sort=points');
    expect(ranking(points)).toEqual([
      ['g.dee', 1, 500],
      ['g.ada', 2, 300],
      ['g.ben', 3, 200],
      ['g.cy', 3, 200],
    ]);
    expect(points.period).toBeNull();
    expect(points.me).toEqual({ rank: 1, value: 500, inBoard: true });

    const sessions = await board('ada', 'board=hall&role=learner&sort=sessions');
    expect(sessions.entries.map((e) => [e.rank, e.value])).toEqual([
      [1, 4],
      [1, 4],
      [3, 1],
    ]);
    expect(sessions.me).toEqual({ rank: null, value: 0, inBoard: true }); // nothing to rank yet
  });

  it('Tutors: by points, sessions or rating (more reviews first on a tie)', async () => {
    expect(ranking(await board('t2', 'board=hall&role=tutor&sort=points'))).toEqual([['g.t1', 1, 1000]]);
    expect(ranking(await board('t2', 'board=hall&role=tutor&sort=sessions'))).toEqual([
      ['g.t2', 1, 9],
      ['g.t1', 2, 5],
    ]);
    expect(ranking(await board('t2', 'board=hall&role=tutor&sort=rating'))).toEqual([
      ['g.t1', 1, 4.8],
      ['g.t2', 1, 4.8],
    ]);
    // A Student looking at the Tutors board isn't on it.
    expect((await board('ada', 'board=hall&role=tutor&sort=points')).me).toEqual({ rank: null, value: 0, inBoard: false });
  });

  it('only tutors are ranked by rating; limit trims the list but not your rank', async () => {
    const res = await as('ada').get('/leaderboard?role=learner&sort=rating');
    expect(res.status).toBe(400);
    expect(errorCode(res)).toBe('sort_not_available');

    const top1 = await board('cy', 'board=hive&role=learner&sort=points&limit=1');
    expect(top1.entries).toHaveLength(1);
    expect(top1.me).toMatchObject({ rank: 2, value: 200 });
  });

  it('filters by a college named in full, in any case', async () => {
    const cba = 'College of Business and Accountancy';
    await member('kai', { extra: { college: cba } });
    await givePoints(id['kai']!, 40);
    const res = await as('kai').get(`/leaderboard?college=${encodeURIComponent(cba.toLowerCase())}`);
    expect(res.status, JSON.stringify(res.body)).toBe(200);
    const body = res.body as BoardBody;
    expect(ranking(body)).toEqual([['g.kai', 1, 40]]);
    expect(body.me).toEqual({ rank: 1, value: 40, inBoard: true });
    expect(body.colleges).toContain(cba);
  });

  it('checking the board counts toward the daily mission', async () => {
    expect(await mission('ben', 'daily-leaderboard')).toMatchObject({ completed: false });
    await board('ben', 'board=hive');
    expect(await mission('ben', 'daily-leaderboard')).toMatchObject({ completed: true });
  });
});

describe('Hall of Fame seasons', () => {
  interface Champion {
    user: { username: string };
    value: number;
  }
  interface SeasonsBody {
    seasons: { month: string; from: string; to: string; student: Champion | null; tutor: Champion | null }[];
  }
  const seasons = async (query = '') => {
    const res = await as('ada').get(`/leaderboard/seasons${query}`);
    expect(res.status, JSON.stringify(res.body)).toBe(200);
    return (res.body as SeasonsBody).seasons;
  };
  const summary = (list: SeasonsBody['seasons']) =>
    list.map((s) => [s.month, s.student?.user.username ?? null, s.student?.value ?? null, s.tutor?.user.username ?? null, s.tutor?.value ?? null]);

  it('crowns each past month’s top Student by points and top Tutor by sessions, newest first', async () => {
    const tz = t.config.timezone;
    const before = (range: { from: Date }) => monthRange(new Date(range.from.getTime() - 86_400_000), tz);
    const thisMonth = monthRange(t.clock.now(), tz);
    const lastMonth = before(thisMonth);
    const twoAgo = before(lastMonth);
    const key = (range: { from: Date }) => localDate(range.from, tz).slice(0, 7);
    const hour = 3_600_000;
    const slot = (tutor: string, endedAt: Date, status = 'completed') =>
      Slot.collection.insertOne({ tutor: new Types.ObjectId(id[tutor]), status, endedAt });

    // Last month T1 taught two sessions and T2 one; T2 also taught one the month before.
    await slot('t1', new Date(lastMonth.from.getTime() + hour));
    await slot('t1', new Date(lastMonth.to.getTime() - hour));
    await slot('t2', new Date(lastMonth.from.getTime() + 2 * hour));
    await slot('t2', new Date(twoAgo.from.getTime() + 2 * hour));
    // Neither a cancelled session nor this month's counts.
    await slot('t2', new Date(lastMonth.from.getTime() + 3 * hour), 'cancelled');
    await slot('t2', new Date(lastMonth.from.getTime() + 4 * hour), 'cancelled');
    await slot('t2', t.clock.now());
    // A deactivated account with more points last month isn't crowned: Dee keeps it with 500.
    const gone = (await User.findOne({ username: 'g.gone' }).lean())!;
    await PointsEntry.collection.updateMany({ user: gone._id }, { $set: { createdAt: new Date(lastMonth.from.getTime() + hour) } });

    const list = await seasons();
    expect(summary(list)).toEqual([
      [key(lastMonth), 'g.dee', 500, 'g.t1', 2],
      [key(twoAgo), null, null, 'g.t2', 1],
    ]);
    expect(list[0]).toMatchObject({ from: lastMonth.from.toISOString(), to: lastMonth.to.toISOString() });

    // limit counts months back, empty ones included.
    expect(summary(await seasons('?limit=1'))).toEqual([[key(lastMonth), 'g.dee', 500, 'g.t1', 2]]);
    expect((await as('ada').get('/leaderboard/seasons?limit=0')).status).toBe(400);
  });
});

describe('notifications', () => {
  interface ListBody {
    items: { id: string; type: string; read: boolean }[];
    unreadCount: number;
  }

  it('lists, counts and marks as read; only your own', async () => {
    await member('nia');
    let list = (await as('nia').get('/notifications')).body as ListBody;
    expect(list.items.map((n) => n.type)).toEqual(['mission.completed']);
    expect(list.unreadCount).toBe(1);

    await track(t.deps, id['nia']!, 'booking_made');
    list = (await as('nia').get('/notifications')).body as ListBody;
    expect(list.items.map((n) => n.type)).toEqual(['mission.completed', 'mission.completed']);
    expect(list.unreadCount).toBe(2);
    expect(sent('notification:new', id['nia']).at(-1)).toMatchObject({ unreadCount: 2, notification: { type: 'mission.completed', read: false } });

    const first = list.items[0]!;
    expect((await as('kim').post(`/notifications/${first.id}/read`)).status).toBe(404);
    let res = await as('nia').post(`/notifications/${first.id}/read`);
    expect(res.body).toMatchObject({ notification: { id: first.id, read: true }, unreadCount: 1 });
    res = await as('nia').post(`/notifications/${first.id}/read`); // again: same answer
    expect(res.body).toMatchObject({ notification: { read: true }, unreadCount: 1 });
    expect(sent('notifications:unread', id['nia']).at(-1)).toEqual({ unreadCount: 1 });

    res = await as('nia').post('/notifications/read-all');
    expect(res.body).toEqual({ unreadCount: 0 });
    expect(((await as('nia').get('/notifications')).body as ListBody).items.every((n) => n.read)).toBe(true);
    expect(((await as('kim').get('/notifications')).body as ListBody).unreadCount).toBeGreaterThan(0); // not hers
  });
});

describe('a new day', () => {
  it('opens the daily missions again; the week keeps counting', async () => {
    const now = t.clock.now();
    t.clock.advance(periodEnd('daily', now, t.config.timezone).getTime() - now.getTime() + 60_000);
    token['kim'] = (await loginAs(t.app, 'g.kim')).accessToken; // old tokens expired with the clock

    const login = (await mission('kim', 'daily-login'))!;
    expect(login).toMatchObject({ count: 1, completed: true, claimed: false });
    expect((await as('kim').post(`/missions/${login.id}/claim`)).status).toBe(200);
    expect(await mission('kim', 'daily-book')).toMatchObject({ count: 0, completed: false });

    const sameWeek = periodKey('weekly', now, t.config.timezone) === periodKey('weekly', t.clock.now(), t.config.timezone);
    expect(await mission('kim', 'weekly-book-3')).toMatchObject(sameWeek ? { count: 3, claimed: true } : { count: 0, claimed: false });
  });
});

describe('the day streak', () => {
  it('counts the days in a row with a login, and marks this week’s days', async () => {
    const tz = t.config.timezone;
    const today = localDate(t.clock.now(), tz);
    const login = (await Mission.findOne({ key: 'daily-login' }).lean())!;
    const loggedIn = (daysAgo: number) =>
      MissionProgress.create({ user: id['sol'], mission: login._id, periodKey: `D${shiftDate(today, -daysAgo)}`, count: 1 });
    const weekOf = (daysAgo: number[]) => {
      const monday = weekStartDate(t.clock.now(), tz);
      const days = new Set(daysAgo.map((d) => shiftDate(today, -d)));
      return Array.from({ length: 7 }, (_, i) => days.has(shiftDate(monday, i)));
    };

    await member('sol'); // signing in counts today
    expect((await missions('sol')).streak).toEqual({ days: 1, today: true, week: weekOf([0]) });

    await loggedIn(1);
    await loggedIn(2);
    await loggedIn(4); // a day missed before this one
    expect((await missions('sol')).streak).toEqual({ days: 3, today: true, week: weekOf([0, 1, 2, 4]) });

    // Until today counts, the streak runs to yesterday.
    await MissionProgress.deleteOne({ user: id['sol'], mission: login._id, periodKey: `D${today}` });
    expect((await missions('sol')).streak).toEqual({ days: 2, today: false, week: weekOf([1, 2, 4]) });

    // Nothing counts the days while the login mission is switched off.
    await Mission.updateOne({ _id: login._id }, { $set: { active: false } });
    expect((await missions('sol')).streak).toBeNull();
    await Mission.updateOne({ _id: login._id }, { $set: { active: true } });
  });
});
