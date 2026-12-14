import type { Express } from 'express';
import request from 'supertest';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { routeTable } from '../src/app.js';
import type { RouteInfo } from '../src/http/routes.js';
import { Registration } from '../src/models/registration.js';
import { approveRegistration } from '../src/modules/registrations/registrations.service.js';
import { setupTestApp, type TestHarness } from './helpers/app.js';
import { bearer, createTestUser, loginAs, testImage, type ErrorBody } from './helpers/factories.js';

let t: TestHarness;

beforeAll(async () => {
  t = await setupTestApp();
});

afterAll(async () => {
  await t.close();
});

const samplePath = (route: RouteInfo) => route.fullPath.replace(/:(\w+)/g, 'sample');

function send(app: Express, route: RouteInfo, token?: string) {
  const req = request(app)[route.method](samplePath(route));
  return token ? req.set('Authorization', bearer(token)) : req;
}

describe('route table', () => {
  for (const [name, getApp] of [
    ['public', () => t.app],
    ['admin', () => t.adminApp],
  ] as const) {
    it(`${name} listener: every private route refuses a request without a token`, async () => {
      const routes = routeTable(getApp());
      const privateRoutes = routes.filter((r) => r.access === 'user' || r.access === 'roles');
      expect(privateRoutes.length).toBeGreaterThan(0);
      for (const route of privateRoutes) {
        const res = await send(getApp(), route);
        expect(res.status, `${route.method.toUpperCase()} ${route.fullPath}`).toBe(401);
        expect((res.body as ErrorBody).error.code).toBe('unauthorized');
      }
    });
  }

  it('public routes are only the ones meant to be public', () => {
    const publicRoutes = (app: Express) =>
      routeTable(app)
        .filter((r) => r.access === 'public')
        .map((r) => `${r.method.toUpperCase()} ${r.fullPath}`)
        .sort();
    // Auth, read-only browsing for guests (catalog), and app updates (an out-of-date app must hear
    // of a newer one before anyone logs in). Nothing that changes data apart from auth.
    expect(publicRoutes(t.app)).toEqual([
      'GET /api/v1/categories',
      'GET /api/v1/categories/:id/sessions',
      'GET /api/v1/featured-tutors',
      'GET /api/v1/files/sessions/:name',
      'GET /api/v1/search',
      'GET /api/v1/sessions/:id/reviews',
      'GET /api/v1/sessions/:id/slots',
      'GET /api/v1/updates/:id/file',
      'GET /api/v1/updates/latest',
      'POST /api/v1/auth/login',
      'POST /api/v1/auth/logout',
      'POST /api/v1/auth/refresh',
      'POST /api/v1/auth/register',
      'POST /api/v1/auth/registration-status',
    ]);
    expect(publicRoutes(t.adminApp)).toEqual([
      'GET /api/v1/files/sessions/:name',
      'POST /api/v1/auth/login',
      'POST /api/v1/auth/logout',
      'POST /api/v1/auth/refresh',
    ]);
  });

  it('pages open to guests that add "yours" when signed in are read-only, and on the public listener only', () => {
    const optional = (app: Express) =>
      routeTable(app)
        .filter((r) => r.access === 'optional')
        .map((r) => `${r.method.toUpperCase()} ${r.fullPath}`)
        .sort();
    expect(optional(t.app)).toEqual(['GET /api/v1/feed', 'GET /api/v1/sessions/:id', 'GET /api/v1/tutors/:id']);
    expect(optional(t.adminApp)).toEqual([]);
  });

  it('those pages still refuse a token that does not hold up, rather than treating it as a guest', async () => {
    for (const route of routeTable(t.app).filter((r) => r.access === 'optional')) {
      const label = `${route.method.toUpperCase()} ${route.fullPath}`;
      const res = await send(t.app, route, 'not-a-real-token');
      expect(res.status, label).toBe(401);
      expect((res.body as ErrorBody).error.code, label).toBe('unauthorized');
      const malformed = await request(t.app)[route.method](samplePath(route)).set('Authorization', 'Basic abc');
      expect(malformed.status, label).toBe(401);
    }
  });

  it('admin-only routes exist only on the admin listener', () => {
    const adminOnly = routeTable(t.adminApp).filter((r) => r.roles?.includes('admin'));
    expect(adminOnly.length).toBeGreaterThan(0);
    const publicPaths = new Set(routeTable(t.app).map((r) => r.fullPath));
    for (const route of adminOnly) expect(publicPaths.has(route.fullPath), route.fullPath).toBe(false);
  });

  it('on the public listener every admin route answers 404, signed in or not', async () => {
    // (Admin accounts can't sign in here at all; a student's token is the strongest one this listener issues.)
    await createTestUser(t.deps, { username: 'sec.public.learner' });
    const { accessToken } = await loginAs(t.app, 'sec.public.learner');
    const adminOnly = routeTable(t.adminApp).filter((r) => r.roles?.includes('admin'));
    expect(adminOnly.length).toBeGreaterThan(40);
    for (const route of adminOnly) {
      const label = `${route.method.toUpperCase()} ${route.fullPath}`;
      expect((await send(t.app, route)).status, label).toBe(404);
      const res = await send(t.app, route, accessToken);
      expect(res.status, label).toBe(404);
      expect((res.body as ErrorBody).error.code, label).toBe('not_found');
    }
  });

  it('every private route on the admin listener refuses a signed-in learner', async () => {
    // A learner can't get an admin-listener token at all; forge the closest thing: an admin
    // who is demoted after logging in.
    const { user } = await createTestUser(t.deps, { username: 'sec.demoted', roles: ['admin'] });
    const { accessToken } = await loginAs(t.adminApp, 'sec.demoted');
    user.roles = ['learner'];
    await user.save();
    for (const route of routeTable(t.adminApp).filter((r) => r.access === 'user' || r.access === 'roles')) {
      const res = await send(t.adminApp, route, accessToken);
      expect(res.status, `${route.method.toUpperCase()} ${route.fullPath}`).toBe(403);
    }
  });
});

describe('no secrets in any response', () => {
  it('no password hash, token hash or bcrypt string appears anywhere in a full sign-up → login → profile flow', async () => {
    const bodies: string[] = [];
    const keep = (res: request.Response) => {
      bodies.push(res.text ?? '');
      return res;
    };

    keep(
      await request(t.app)
        .post('/api/v1/auth/register')
        .field('studentId', '2024-55555')
        .field('fullName', 'Secret Keeper')
        .field('course', 'BSIT')
        .field('yearLevel', '1')
        .field('college', 'CCS')
        .field('username', 'secret.keeper')
        .field('password', 'honeybee123')
        .attach('idPhoto', await testImage(), 'id.png'),
    );
    keep(await request(t.app).post('/api/v1/auth/registration-status').send({ username: 'secret.keeper', studentId: '202455555' }));
    keep(await request(t.app).post('/api/v1/auth/login').send({ username: 'secret.keeper', password: 'honeybee123' }));

    const adminId = (await createTestUser(t.deps, { username: 'sec.admin', roles: ['admin'] })).id;
    const reg = await Registration.findOne({ username: 'secret.keeper' }).lean();
    await approveRegistration(t.deps, String(reg!._id), { adminId, meta: {} });

    const login = keep(await request(t.app).post('/api/v1/auth/login').send({ username: 'secret.keeper', password: 'honeybee123' }));
    const { accessToken, refreshToken } = login.body as { accessToken: string; refreshToken: string };
    const authed = (r: request.Test) => r.set('Authorization', bearer(accessToken));

    keep(await authed(request(t.app).get('/api/v1/me')));
    keep(await authed(request(t.app).patch('/api/v1/me')).send({ bio: 'hi' }));
    keep(await authed(request(t.app).post('/api/v1/me/avatar')).attach('avatar', await testImage(), 'a.png'));
    keep(await authed(request(t.app).get('/api/v1/users/lookup')).query({ q: 'secret' }));
    const refreshed = keep(await request(t.app).post('/api/v1/auth/refresh').send({ refreshToken }));
    keep(
      await request(t.app)
        .post('/api/v1/auth/change-password')
        .set('Authorization', bearer((refreshed.body as { accessToken: string }).accessToken))
        .send({ currentPassword: 'honeybee123', newPassword: 'newHoney456' }),
    );
    keep(await request(t.adminApp).post('/api/v1/auth/login').send({ username: 'sec.admin', password: 'honeybee123' }));

    expect(bodies.length).toBe(11);
    for (const body of bodies) {
      expect(body).not.toMatch(/passwordHash|tokenHash|tokenVersion|\$2[aby]\$/);
    }
  });

  it('the JSON writer drops secret fields even if a handler sends a raw document', async () => {
    const { user } = await createTestUser(t.deps, { username: 'sec.raw' });
    const app = (await import('express')).default();
    app.set('json replacer', t.app.get('json replacer') as unknown);
    app.get('/raw', (_req, res) => {
      res.json({ ...user.toObject(), passwordHash: 'x', nested: { tokenHash: 'y' } });
    });
    const res = await request(app).get('/raw');
    expect(res.text).not.toMatch(/passwordHash|tokenHash/);
  });
});
