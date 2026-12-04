import request from 'supertest';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { AuditLog } from '../src/models/audit-log.js';
import { User } from '../src/models/user.js';
import { approveTutorApplication, rejectTutorApplication } from '../src/modules/tutor/applications.service.js';
import { setupTestApp, type TestHarness } from './helpers/app.js';
import { bearer, createTestCategory, createTestTutor, createTestUser, loginAs, type ErrorBody } from './helpers/factories.js';

let t: TestHarness;
let adminId: string;
let categoryId: string;

beforeAll(async () => {
  t = await setupTestApp();
  adminId = (await createTestUser(t.deps, { username: 'ta.admin', roles: ['admin'] })).id;
  categoryId = String((await createTestCategory({ name: 'Programming' }))._id);
});

afterAll(async () => {
  await t.close();
});

const review = () => ({ adminId, meta: {} });
const errorCode = (res: request.Response) => (res.body as ErrorBody).error.code;
const as = (token: string) => ({
  get: (path: string) => request(t.app).get(`/api/v1${path}`).set('Authorization', bearer(token)),
  post: (path: string, body: object = {}) => request(t.app).post(`/api/v1${path}`).set('Authorization', bearer(token)).send(body),
  patch: (path: string, body: object) => request(t.app).patch(`/api/v1${path}`).set('Authorization', bearer(token)).send(body),
});
const application = (overrides: object = {}) => ({
  headline: 'BSIT 3rd year, Java and SQL',
  skills: ['Java', 'SQL'],
  categoryIds: [categoryId],
  about: 'I have helped my blockmates with programming for two semesters.',
  ...overrides,
});
const newSession = () => ({
  categoryId,
  title: 'Java Fundamentals',
  description: 'Variables, data types, loops and methods.',
  skills: ['Java'],
  priceHoney: 95,
});

describe('apply as tutor', () => {
  let token: string;
  let userId: string;

  beforeAll(async () => {
    userId = (await createTestUser(t.deps, { username: 'ta.learner' })).id;
    token = (await loginAs(t.app, 'ta.learner')).accessToken;
  });

  it('checks the application', async () => {
    const res = await as(token).post('/me/apply-tutor', application({ categoryIds: [], about: 'short' }));
    expect(res.status).toBe(400);
    const unknown = await as(token).post('/me/apply-tutor', application({ categoryIds: ['0123456789abcdef01234567'] }));
    expect(errorCode(unknown)).toBe('invalid_category');
  });

  it('records a pending application, once', async () => {
    const res = await as(token).post('/me/apply-tutor', application());
    expect(res.status).toBe(201);
    expect(res.body).toMatchObject({ user: { beeType: 'apprentice', tutorApplication: { status: 'pending' } } });
    expect(errorCode(await as(token).post('/me/apply-tutor', application()))).toBe('application_pending');
    // Still a learner until an admin approves.
    expect((await as(token).post('/tutor/sessions', newSession())).status).toBe(403);
  });

  it('approval makes them a tutor at once, with the profile they applied with', async () => {
    await approveTutorApplication(t.deps, userId, review());

    const me = await as(token).get('/me');
    expect(me.body).toMatchObject({
      user: {
        roles: ['learner', 'tutor'],
        beeType: 'forager',
        tutor: { headline: 'BSIT 3rd year, Java and SQL', skills: ['Java', 'SQL'], categoryIds: [categoryId] },
        tutorApplication: { status: 'approved' },
      },
    });
    // The same access token now reaches tutor tools: roles are checked on every request.
    expect((await as(token).post('/tutor/sessions', newSession())).status).toBe(201);
    expect(errorCode(await as(token).post('/me/apply-tutor', application()))).toBe('already_tutor');
    expect(await AuditLog.exists({ action: 'tutor_application.approved', 'target.id': userId })).toBeTruthy();
    await expect(approveTutorApplication(t.deps, userId, review())).rejects.toMatchObject({ status: 404 });
  });
});

describe('rejected applications', () => {
  it('need a note, show it to the learner, and allow applying again', async () => {
    const { id } = await createTestUser(t.deps, { username: 'ta.rejected' });
    const token = (await loginAs(t.app, 'ta.rejected')).accessToken;
    await as(token).post('/me/apply-tutor', application());

    await expect(rejectTutorApplication(t.deps, id, { ...review(), note: ' ' })).rejects.toMatchObject({ code: 'note_required' });
    await rejectTutorApplication(t.deps, id, { ...review(), note: 'Add a sample lesson plan.' });

    expect((await as(token).get('/me')).body).toMatchObject({
      user: { roles: ['learner'], tutorApplication: { status: 'rejected', note: 'Add a sample lesson plan.' } },
    });
    const again = await as(token).post('/me/apply-tutor', application({ about: 'Here is my sample lesson plan for Java loops, step by step.' }));
    expect(again.status).toBe(201);
    expect(again.body).toMatchObject({ user: { tutorApplication: { status: 'pending' } } });
    const stored = await User.findById(id).lean();
    expect(stored?.tutorApplication?.review?.note).toBeUndefined();
  });
});

describe('tutor profile', () => {
  it('lets a tutor edit headline, skills and categories', async () => {
    await createTestTutor(t.deps, { username: 'ta.tutor' });
    const token = (await loginAs(t.app, 'ta.tutor')).accessToken;
    const res = await as(token).patch('/tutor/profile', { headline: 'Data structures, gently explained', skills: ['Algorithms'] });
    expect(res.status).toBe(200);
    expect(res.body).toMatchObject({ user: { tutor: { headline: 'Data structures, gently explained', skills: ['Algorithms'] } } });
    expect((await as(token).patch('/tutor/profile', { gcash: { number: '1' } })).status).toBe(400);
  });

  it('is for tutors only', async () => {
    await createTestUser(t.deps, { username: 'ta.notutor' });
    const token = (await loginAs(t.app, 'ta.notutor')).accessToken;
    expect((await as(token).patch('/tutor/profile', { headline: 'I want to be listed' })).status).toBe(403);
  });
});
