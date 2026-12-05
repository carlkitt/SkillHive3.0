import { existsSync, readFileSync } from 'node:fs';
import { mkdir, mkdtemp, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import mongoose from 'mongoose';
import request from 'supertest';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { initModels } from '../src/db/models.js';
import { AuditLog } from '../src/models/audit-log.js';
import { Conversation } from '../src/models/conversation.js';
import { InventoryItem } from '../src/models/inventory-item.js';
import { Message } from '../src/models/message.js';
import { PointsEntry } from '../src/models/points-entry.js';
import { Registration } from '../src/models/registration.js';
import { ShopItem } from '../src/models/shop-item.js';
import { Slot } from '../src/models/slot.js';
import { TutoringSession } from '../src/models/tutoring-session.js';
import { User } from '../src/models/user.js';
import { ensureDefaultMissions } from '../src/modules/gamification/missions.service.js';
import { parseSqlDump } from '../src/modules/import/sql-dump.js';
import { applyImport, importOptionsFrom, ImportError, planImport, type ImportPlan } from '../src/modules/import/v1-import.js';
import { approveRegistration } from '../src/modules/registrations/registrations.service.js';
import { localParts } from '../src/modules/wallet/money.js';
import { setupTestApp, type TestHarness } from './helpers/app.js';
import { bearer, createTestUser, loginAs, testImage, type ErrorBody } from './helpers/factories.js';

const FIXTURE = readFileSync(path.join(import.meta.dirname, 'fixtures', 'v1-sample.sql'), 'utf8');
const REAL_DUMP = path.join(import.meta.dirname, '..', '.local', 'skillhivedb-v1.sql');

let t: TestHarness;

beforeAll(async () => {
  t = await setupTestApp();
});

afterAll(async () => {
  await t.close();
});

async function freshDatabase() {
  await mongoose.connection.dropDatabase();
  await initModels();
  await ensureDefaultMissions();
}

const plan = (options: { resetPasswords?: boolean; assetsDir?: string; weeks?: number } = {}): ImportPlan =>
  planImport(parseSqlDump(FIXTURE), importOptionsFrom(t.deps, options));
const tableRow = (p: ImportPlan, name: string) => p.report.tables.find((r) => r.table === name)!;

/** Signs in an imported account: the first time with the v1 password, which must then be changed. */
const NEW_PASSWORD = 'freshbee789';
async function tokenFor(username: string, v1Password: string): Promise<string> {
  const first = await request(t.app).post('/api/v1/auth/login').send({ username, password: v1Password });
  if (first.status !== 200) return (await loginAs(t.app, username, NEW_PASSWORD)).accessToken;
  const body = first.body as { accessToken: string; user: { mustChangePassword: boolean } };
  expect(body.user.mustChangePassword).toBe(true);
  await request(t.app)
    .post('/api/v1/auth/change-password')
    .set('Authorization', bearer(body.accessToken))
    .send({ currentPassword: v1Password, newPassword: NEW_PASSWORD })
    .expect(200);
  return (await loginAs(t.app, username, NEW_PASSWORD)).accessToken;
}

describe('dry run', () => {
  it('reports every v1 table: rows, imported, skipped with reasons; nothing written', async () => {
    const p = plan();
    expect(p.report.dryRun).toBe(true);
    expect(p.report.conflictBlocks).toBe(2);
    const row = (name: string) => {
      const r = tableRow(p, name);
      return [r.rows, r.imported, r.skipped];
    };
    expect(row('users')).toEqual([5, 4, { 'admin account (2.0 admins are made with npm run create-admin)': 1 }]);
    expect(row('enrolled_students')).toEqual([3, 2, { 'student ID listed twice': 1 }]);
    expect(row('official_students')).toEqual([1, 0, { 'no name': 1 }]);
    expect(row('pending_registrations')).toEqual([
      3,
      1,
      { 'already approved (the account is in users, if v1 kept it)': 1, 'username or student ID already has an account': 1 },
    ]);
    expect(row('sessions')).toEqual([3, 2, { 'tutor not imported': 1 }]);
    expect(row('available_times')).toEqual([
      7,
      2,
      {
        'every date overlapped': 1,
        'session not imported': 1,
        'tutor deactivated': 1,
        'day or time not readable': 1,
        'time not usable (15 minutes to 4 hours, same day)': 1,
      },
    ]);
    expect(row('featured_tutors')).toEqual([3, 2, { 'tutor not imported': 1 }]);
    expect(row('shop_items')).toEqual([5, 4, { 'kind not in 2.0 (only borders, badges and vouchers)': 1 }]);
    expect(row('user_inventory')).toEqual([
      7,
      3,
      {
        'owned twice in v1 (kept once)': 1,
        'voucher already used on a v1 booking': 1,
        'voucher had ended in v1': 1,
        'owner not imported': 1,
      },
    ]);
    expect(row('conversations')).toEqual([4, 2, { 'someone in it was not imported': 1, 'group chat (2.0 has none)': 1 }]);
    expect(row('messages')).toEqual([7, 3, { 'saved twice by v1 (kept once)': 1, 'deleted in v1': 1, 'chat not imported': 1, 'sender not in the chat': 1 }]);
    expect(row('bookings')).toEqual([1, 0, { 'not carried over': 1 }]);
    expect(row('legacy_stuff')).toEqual([2, 0, { 'unknown table': 2 }]);
    expect(row('rewards')).toEqual([0, 0, {}]);

    expect(p.report.created).toEqual({
      users: 4,
      rosterStudents: 2,
      registrations: 1,
      categories: 2,
      sessions: 2,
      slots: 2,
      featuredTutors: 2,
      shopItems: 4,
      inventoryItems: 3,
      pointsLedger: 2,
      conversations: 1,
      messages: 3,
    });
    expect(p.report.passwords).toEqual({ bcryptKept: 3, plainTextHashed: 2, replaced: 0 });
    const warnings = p.report.warnings.join('\n');
    expect(warnings).toContain('users #5: email "not-an-email" isn\'t valid');
    expect(warnings).toContain('users #5: year level 0 isn\'t 1–6');
    expect(warnings).toContain('users #5: had a tutor application waiting in v1');
    expect(warnings).toContain('available_times #7: 30 seats lowered to 9');
    expect(warnings).toContain('available_times #7: v1 lists another tutor');
    expect(warnings).toContain('featured_tutors #2: cara is deactivated');
    expect(warnings).toContain('1 shop item had ended in v1');
    expect(warnings).toContain('2 accounts have their v1 password stored in plain text');
    expect(await User.countDocuments({ roles: 'learner' })).toBe(0);
  });
});

describe('import', () => {
  let adminToken: string;

  beforeAll(async () => {
    await createTestUser(t.deps, { username: 'iv.admin', roles: ['admin'] });
    adminToken = (await loginAs(t.adminApp, 'iv.admin')).accessToken;
    await applyImport(t.deps, plan());
  });

  it('one person, one ID: the v1 user ID, tutors.id and student ID all point to the same account', async () => {
    const ben = (await User.findOne({ username: 'ben' }).lean())!;
    expect(ben).toMatchObject({
      legacy: { v1UserId: 3 },
      roles: ['learner', 'tutor'],
      level: 5,
      xp: 50,
      points: 300,
      pointsEarned: 300,
      mustChangePassword: true,
      bio: 'Java tutor who loves loops. I also teach SQL; ask me anything.',
      tutorProfile: { headline: 'Java tutor who loves loops.', skills: ['Java', 'SQL'], ratingAvg: 4.6, ratingCount: 8, sessionsDone: 7 },
    });
    const java = (await TutoringSession.findOne({ title: 'Java Fundamentals' }).lean())!;
    expect(java).toMatchObject({ priceHoney: 150, skills: ['Java'], ratingAvg: 4.5, ratingCount: 18, completedCount: 8, legacy: { v1SessionId: 20 } });
    expect(java.tutor).toEqual(ben._id);
    expect(ben.tutorProfile!.categories).toEqual([java.category]);

    // featured_tutors used tutors.id 10 → Ben.
    const featured = await request(t.app).get('/api/v1/featured-tutors').query({ category: String(java.category) });
    expect(featured.body).toMatchObject({ source: 'manual', tutors: [{ id: String(ben._id) }] });
    expect((await request(t.app).get('/api/v1/search').query({ q: 'java cruz' })).body).toMatchObject({ sessions: [{ title: 'Java Fundamentals' }] });

    const ana = (await User.findOne({ username: 'ana' }).lean())!;
    expect(ana).toMatchObject({ studentId: '202400002', fullName: 'Ana Reyes', level: 2, points: 50 });
    expect(ana.createdAt.toISOString()).toBe('2025-07-01T02:00:00.000Z'); // 10:00 in Manila
    expect(await User.exists({ username: { $in: ['', 'staff'] } })).toBeNull();
  });

  it('kept bcrypt passwords and hashed plain-text ones work, and everyone must choose a new one; deactivated stays out', async () => {
    await tokenFor('ana', 'honeybee123');
    await tokenFor('ben', 'oldpass123');
    const hash = (await User.findOne({ username: 'ben' }).select('+passwordHash').lean())!.passwordHash;
    expect(hash).toMatch(/^\$2[ab]\$/);
    const cara = await request(t.app).post('/api/v1/auth/login').send({ username: 'cara', password: 'cara12345' });
    expect((cara.body as ErrorBody).error.code).toBe('account_deactivated');
  });

  it('weekly v1 times become dated slots on the right weekday in Manila, seats empty and within the level limit', async () => {
    const slots = await Slot.find().sort({ startsAt: 1 }).lean();
    expect(slots).toHaveLength(2);
    const now = t.clock.now().getTime();
    for (const s of slots) {
      expect(s.startsAt.getTime()).toBeGreaterThan(now + 60 * 60_000);
      expect(s.startsAt.getTime()).toBeLessThan(now + 8 * 24 * 60 * 60_000);
      expect(s).toMatchObject({ bookedCount: 0, status: 'scheduled', mode: 'online' });
    }
    const monday = slots.find((s) => localParts(s.startsAt, 'Asia/Manila').weekday === 1)!;
    expect(localParts(monday.startsAt, 'Asia/Manila').time).toBe('09:00');
    expect(monday).toMatchObject({ capacity: 3, topic: "Loops; and 'arrays'" });
    expect(monday.endsAt.getTime() - monday.startsAt.getTime()).toBe(60 * 60_000);
    const friday = slots.find((s) => localParts(s.startsAt, 'Asia/Manila').weekday === 5)!;
    expect(friday.capacity).toBe(9);
  });

  it('points come with an opening ledger line; inventory, worn items and vouchers carry over; both ledger audits are clean', async () => {
    const ana = (await User.findOne({ username: 'ana' }).lean())!;
    expect(await PointsEntry.findOne({ user: ana._id }).lean()).toMatchObject({ delta: 50, reason: 'opening_balance', balanceAfter: 50 });
    expect(ana.equipped).toMatchObject({ border: { name: 'Blue Border' }, badge: { name: 'Golden Badge' } });

    const token = await tokenFor('ana', 'honeybee123');
    const inventory = (await request(t.app).get('/api/v1/inventory').set('Authorization', bearer(token))).body as {
      borders: { name: string; equipped: boolean }[];
      badges: { name: string }[];
      vouchers: { name: string; voucher: { percentOff: number; code: string } }[];
    };
    expect(inventory.borders).toMatchObject([{ name: 'Blue Border', equipped: true }]);
    expect(inventory.badges).toHaveLength(1);
    expect(inventory.vouchers).toMatchObject([{ name: 'Voucher: 10% Off', voucher: { percentOff: 10, code: 'SAVE10' } }]);
    expect(await ShopItem.findOne({ name: 'Voucher: Old Deal' }).lean()).toMatchObject({ active: false, voucher: { honeyOff: 5, code: 'OLD5' } });
    expect(await InventoryItem.countDocuments()).toBe(3);

    const audit = await request(t.adminApp).get('/api/v1/admin/ledger-audit').set('Authorization', bearer(adminToken));
    expect(audit.body).toMatchObject({ clean: true });
  });

  it('chats: one per pair (two v1 chats merged), duplicates dropped, in time order, nothing unread', async () => {
    expect(await Conversation.countDocuments()).toBe(1);
    const token = await tokenFor('ana', 'honeybee123');
    const chats = (await request(t.app).get('/api/v1/conversations').set('Authorization', bearer(token))).body as {
      conversations: { id: string; unread: number; lastMessage: { preview: string } }[];
    };
    expect(chats.conversations).toMatchObject([{ unread: 0, lastMessage: { preview: 'Thanks again' } }]);
    const thread = (await request(t.app).get(`/api/v1/conversations/${chats.conversations[0]!.id}/messages`).set('Authorization', bearer(token))).body as {
      items: { body: string; createdAt: string }[];
    };
    expect(thread.items.map((m) => m.body)).toEqual(['Hi Ben; can you help with loops?', 'Sure!\nTomorrow at 9?', 'Thanks again']);
    expect(thread.items[0]!.createdAt).toBe('2025-08-19T06:06:13.000Z');
    expect(await Message.countDocuments({ clientId: /^v1-/ })).toBe(3);
  });

  it('a sign-up still waiting comes over scored against the roster, and approving it keeps the v1 password', async () => {
    const reg = (await Registration.findOne({ username: 'gina' }).lean())!;
    expect(reg).toMatchObject({ status: 'pending', wantsToTutor: true, bestScore: 100, course: 'BSCS', yearLevel: 2 });
    const admin = (await User.findOne({ username: 'iv.admin' }).lean())!;
    await approveRegistration(t.deps, String(reg._id), { adminId: String(admin._id), meta: {} });
    const gina = await request(t.app).post('/api/v1/auth/login').send({ username: 'gina', password: 'newbee4567' });
    expect(gina.body).toMatchObject({ user: { roles: ['learner', 'tutor'] } });
  });

  it('is written once: a second import into the same database is refused', async () => {
    const before = await User.countDocuments();
    await expect(applyImport(t.deps, plan())).rejects.toBeInstanceOf(ImportError);
    expect(await User.countDocuments()).toBe(before);
    expect(await AuditLog.countDocuments({ action: 'import.v1' })).toBe(1);
  });
});

describe('options', () => {
  it('--reset-passwords keeps no v1 password; existing admins keep their username; pictures come from --assets', async () => {
    await freshDatabase();
    // An admin made before the import, with a v1 tutor's username and Ana's student ID.
    await createTestUser(t.deps, { username: 'ben', roles: ['admin'], studentId: '202400002' });
    const assets = await mkdtemp(path.join(tmpdir(), 'skillhive-v1-assets-'));
    try {
      await mkdir(path.join(assets, 'assets', 'images', 'profile_icons'), { recursive: true });
      await mkdir(path.join(assets, 'assets', 'images', 'shop_items'), { recursive: true });
      await writeFile(path.join(assets, 'assets', 'images', 'profile_icons', '2.png'), await testImage());
      await writeFile(path.join(assets, 'assets', 'images', 'shop_items', 'border.png'), await testImage());
      await writeFile(path.join(assets, 'assets', 'images', 'shop_items', 'badge.png'), Buffer.from('not an image'));

      const p = plan({ resetPasswords: true, assetsDir: assets });
      expect(p.report.passwords).toEqual({ bcryptKept: 0, plainTextHashed: 0, replaced: 5 });
      expect(p.report.pictures).toMatchObject({ found: 3, missing: 1 });
      const report = await applyImport(t.deps, p);
      expect(report.pictures).toMatchObject({ saved: 2, unreadable: 1 });
      expect(report.warnings.join('\n')).toContain('"ben" is already an admin account here; the imported one is now "ben.v1"');
      expect(report.warnings.join('\n')).toContain('Student ID 202400002 is already on an admin account here; the imported "ana" is left without one.');

      const ana = (await User.findOne({ username: 'ana' }).lean())!;
      expect(ana.avatarPath).toMatch(/^avatars\/[A-Za-z0-9_-]{22}\.webp$/);
      expect(existsSync(t.deps.storage.resolve(ana.avatarPath!)!)).toBe(true);
      const border = (await ShopItem.findOne({ name: 'Blue Border' }).lean())!;
      expect(border.imagePath).toMatch(/^shop\//);
      expect(ana.equipped?.border?.imagePath).toBe(border.imagePath);
      expect((await InventoryItem.findOne({ owner: ana._id, kind: 'border' }).lean())!.imagePath).toBe(border.imagePath);

      expect(await User.exists({ username: 'ben.v1', roles: 'tutor' })).toBeTruthy();
      const old = await request(t.app).post('/api/v1/auth/login').send({ username: 'ana', password: 'honeybee123' });
      expect((old.body as ErrorBody).error.code).toBe('invalid_credentials');
    } finally {
      await rm(assets, { recursive: true, force: true });
    }
  });

  it('--weeks makes that many dated slots from each weekly time', () => {
    expect(plan({ weeks: 3 }).report.created.slots).toBe(6);
  });
});

describe.skipIf(!existsSync(REAL_DUMP))('the real SkillHive 1 dump (only where backend/.local has it)', () => {
  it('imports with a report for every table and no errors; the ledgers stay clean', async () => {
    await freshDatabase();
    const p = planImport(parseSqlDump(readFileSync(REAL_DUMP, 'utf8')), importOptionsFrom(t.deps, {}));
    expect(p.report.tables.length).toBeGreaterThanOrEqual(32);
    const report = await applyImport(t.deps, p);
    expect(await User.countDocuments({ roles: 'learner' })).toBe(report.created['users']);
    expect(await Message.countDocuments()).toBe(report.created['messages']);
    await createTestUser(t.deps, { username: 'iv.real.admin', roles: ['admin'], studentId: 'ADMIN0001' });
    const token = (await loginAs(t.adminApp, 'iv.real.admin')).accessToken;
    expect((await request(t.adminApp).get('/api/v1/admin/ledger-audit').set('Authorization', bearer(token))).body).toMatchObject({ clean: true });
  });
});
