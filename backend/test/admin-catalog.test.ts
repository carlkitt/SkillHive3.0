import request from 'supertest';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { AuditLog } from '../src/models/audit-log.js';
import { Mission } from '../src/models/mission.js';
import { setupTestApp, type TestHarness } from './helpers/app.js';
import { bearer, createTestTutor, createTestUser, loginAs, testImage, type ErrorBody } from './helpers/factories.js';

let t: TestHarness;
let adminToken: string;
let learnerToken: string;

beforeAll(async () => {
  t = await setupTestApp();
  await createTestUser(t.deps, { username: 'ac.admin', roles: ['admin'] });
  await createTestUser(t.deps, { username: 'ac.learner' });
  adminToken = (await loginAs(t.adminApp, 'ac.admin')).accessToken;
  learnerToken = (await loginAs(t.app, 'ac.learner')).accessToken;
});

afterAll(async () => {
  await t.close();
});

const admin = {
  get: (p: string) => request(t.adminApp).get(`/api/v1${p}`).set('Authorization', bearer(adminToken)),
  post: (p: string, body: object = {}) => request(t.adminApp).post(`/api/v1${p}`).set('Authorization', bearer(adminToken)).send(body),
  patch: (p: string, body: object = {}) => request(t.adminApp).patch(`/api/v1${p}`).set('Authorization', bearer(adminToken)).send(body),
  delete: (p: string) => request(t.adminApp).delete(`/api/v1${p}`).set('Authorization', bearer(adminToken)),
};
const learner = { get: (p: string) => request(t.app).get(`/api/v1${p}`).set('Authorization', bearer(learnerToken)) };
const errorCode = (res: request.Response) => (res.body as ErrorBody).error.code;

describe('categories', () => {
  it('are created with a slug from the name, kept unique, and hidden from the app when inactive', async () => {
    const res = await admin.post('/admin/catalog/categories', { name: 'Web Development', icon: 'code', color: '#6E5BD8' });
    expect(res.status, JSON.stringify(res.body)).toBe(201);
    const { category } = res.body as { category: { id: string; slug: string; sortOrder: number; active: boolean } };
    expect(category).toMatchObject({ slug: 'web-development', active: true, sessionCount: 0 });
    expect(errorCode(await admin.post('/admin/catalog/categories', { name: 'Web Dev Again', slug: 'web-development' }))).toBe('slug_taken');
    expect(errorCode(await admin.post('/admin/catalog/categories', { name: 'Bad Colour', color: 'orange' }))).toBe('validation_failed');

    const publicList = async () => ((await request(t.app).get('/api/v1/categories')).body as { categories: { id: string }[] }).categories.map((c) => c.id);
    expect(await publicList()).toContain(category.id);
    await admin.patch(`/admin/catalog/categories/${category.id}`, { active: false, name: 'Web Dev' }).expect(200);
    expect(await publicList()).not.toContain(category.id);
    const all = (await admin.get('/admin/catalog/categories')).body as { categories: { id: string; active: boolean; name: string }[] };
    expect(all.categories.find((c) => c.id === category.id)).toMatchObject({ active: false, name: 'Web Dev' });
    expect(await AuditLog.countDocuments({ action: { $in: ['category.created', 'category.updated'] } })).toBe(2);
  });
});

describe('featured tutors', () => {
  it('picks show in the app while within their dates; an ended pick falls back to the automatic list', async () => {
    const category = ((await admin.post('/admin/catalog/categories', { name: 'Mathematics' })).body as { category: { id: string } }).category;
    const tutor = await createTestTutor(t.deps, { username: 'ac.tutor', fullName: 'Featured Tutor' });
    const notTutor = await createTestUser(t.deps, { username: 'ac.not.tutor' });

    expect(errorCode(await admin.post('/admin/catalog/featured', { categoryId: category.id, tutorId: notTutor.id }))).toBe('not_a_tutor');
    const created = await admin.post('/admin/catalog/featured', { categoryId: category.id, tutorId: tutor.id, sortOrder: 1 });
    expect(created.status).toBe(201);
    const pick = (created.body as { featured: { id: string; showing: boolean; tutor: { id: string } } }).featured;
    expect(pick).toMatchObject({ showing: true, tutor: { id: tutor.id }, categoryName: 'Mathematics' });
    expect(errorCode(await admin.post('/admin/catalog/featured', { categoryId: category.id, tutorId: tutor.id }))).toBe('already_featured');

    const shown = await request(t.app).get('/api/v1/featured-tutors').query({ category: category.id });
    expect(shown.body).toMatchObject({ source: 'manual', tutors: [{ id: tutor.id }] });

    const past = new Date(t.clock.now().getTime() - 60_000).toISOString();
    expect(errorCode(await admin.patch(`/admin/catalog/featured/${pick.id}`, { startsAt: new Date().toISOString(), endsAt: past }))).toBe('invalid_window');
    const ended = await admin.patch(`/admin/catalog/featured/${pick.id}`, { endsAt: past });
    expect(ended.body).toMatchObject({ featured: { showing: false } });
    expect((await request(t.app).get('/api/v1/featured-tutors').query({ category: category.id })).body).toMatchObject({ source: 'auto' });
    await admin.patch(`/admin/catalog/featured/${pick.id}`, { endsAt: null }).expect(200);

    const list = (await admin.get('/admin/catalog/featured').query({ categoryId: category.id })).body as { featured: { id: string }[] };
    expect(list.featured.map((f) => f.id)).toEqual([pick.id]);
    expect((await admin.delete(`/admin/catalog/featured/${pick.id}`)).status).toBe(204);
    expect((await admin.delete(`/admin/catalog/featured/${pick.id}`)).status).toBe(404);
  });
});

describe('shop items and vouchers', () => {
  it('borders get art; vouchers need exactly one kind of discount; the app shows what is on sale', async () => {
    const border = await admin.post('/admin/catalog/shop-items', { kind: 'border', name: 'Golden Comb', pricePoints: 300, minLevel: 3 });
    expect(border.status, JSON.stringify(border.body)).toBe(201);
    const item = (border.body as { item: { id: string; imageUrl: string | null; sold: number } }).item;
    expect(item).toMatchObject({ imageUrl: null, sold: 0, active: true });

    expect(errorCode(await admin.post('/admin/catalog/shop-items', { kind: 'voucher', name: 'No terms', pricePoints: 50 }))).toBe('validation_failed');
    expect(
      errorCode(await admin.post('/admin/catalog/shop-items', { kind: 'voucher', name: 'Both', pricePoints: 50, voucher: { percentOff: 10, honeyOff: 5 } })),
    ).toBe('validation_failed');
    expect(
      errorCode(await admin.post('/admin/catalog/shop-items', { kind: 'badge', name: 'Badge with terms', pricePoints: 50, voucher: { honeyOff: 5 } })),
    ).toBe('validation_failed');
    const voucher = await admin.post('/admin/catalog/shop-items', { kind: 'voucher', name: '10% off', pricePoints: 80, voucher: { percentOff: 10, code: 'save10' } });
    expect(voucher.body).toMatchObject({ item: { kind: 'voucher', voucher: { percentOff: 10, code: 'SAVE10' } } });

    const art = await request(t.adminApp)
      .post(`/api/v1/admin/catalog/shop-items/${item.id}/image`)
      .set('Authorization', bearer(adminToken))
      .attach('image', await testImage(), 'border.png');
    expect(art.status).toBe(200);
    const imageUrl = (art.body as { item: { imageUrl: string } }).item.imageUrl;
    expect(imageUrl).toMatch(/^\/api\/v1\/files\/shop\/[A-Za-z0-9_-]{22}\.webp$/);
    const file = await request(t.app).get(imageUrl).set('Authorization', bearer(learnerToken));
    expect(file.status).toBe(200);
    expect(file.headers['content-type']).toBe('image/webp');
    expect((await request(t.app).get(imageUrl)).status).toBe(401);

    await admin.patch(`/admin/catalog/shop-items/${item.id}`, { pricePoints: 250 }).expect(200);
    expect(errorCode(await admin.patch(`/admin/catalog/shop-items/${item.id}`, { voucher: { honeyOff: 5 } }))).toBe('not_a_voucher');
    expect(errorCode(await admin.patch(`/admin/catalog/shop-items/${item.id}`, { kind: 'badge' }))).toBe('validation_failed');

    const shop = (await learner.get('/shop')).body as { items: { id: string; pricePoints: number; imageUrl: string | null }[] };
    expect(shop.items.find((i) => i.id === item.id)).toMatchObject({ pricePoints: 250, imageUrl });

    await admin.patch(`/admin/catalog/shop-items/${item.id}`, { active: false }).expect(200);
    expect(((await learner.get('/shop')).body as { items: { id: string }[] }).items.map((i) => i.id)).not.toContain(item.id);
    expect(((await admin.get('/admin/catalog/shop-items')).body as { items: { id: string }[] }).items.map((i) => i.id)).toContain(item.id);
  });
});

describe('missions', () => {
  it('the defaults can be edited (not their event or period) and new ones added', async () => {
    const list = (await admin.get('/admin/catalog/missions')).body as { missions: { id: string; key: string }[] };
    expect(list.missions.length).toBeGreaterThanOrEqual(9);
    const login = list.missions.find((m) => m.key === 'daily-login')!;

    const edited = await admin.patch(`/admin/catalog/missions/${login.id}`, { rewardPoints: 15, title: 'Visit the hive today' });
    expect(edited.body).toMatchObject({ mission: { key: 'daily-login', rewardPoints: 15, title: 'Visit the hive today' } });
    expect(errorCode(await admin.patch(`/admin/catalog/missions/${login.id}`, { event: 'booking_made' }))).toBe('validation_failed');
    const mine = (await learner.get('/missions')).body as { missions: { key: string; rewardPoints: number; title: string }[] };
    expect(mine.missions.find((m) => m.key === 'daily-login')).toMatchObject({ rewardPoints: 15, title: 'Visit the hive today' });

    const created = await admin.post('/admin/catalog/missions', {
      key: 'weekly-message-10',
      title: 'Send 10 messages',
      period: 'weekly',
      event: 'message_sent',
      target: 10,
      rewardPoints: 40,
      rewardXp: 20,
    });
    expect(created.status, JSON.stringify(created.body)).toBe(201);
    expect(created.body).toMatchObject({ mission: { key: 'weekly-message-10', audience: 'all', active: true } });
    expect(errorCode(await admin.post('/admin/catalog/missions', { key: 'weekly-message-10', title: 'Again', period: 'weekly', event: 'message_sent', target: 1, rewardPoints: 1, rewardXp: 1 }))).toBe(
      'mission_key_taken',
    );
    expect(await Mission.exists({ key: 'weekly-message-10', active: true })).toBeTruthy();
  });
});
