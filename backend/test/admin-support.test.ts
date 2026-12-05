import request from 'supertest';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { AuditLog } from '../src/models/audit-log.js';
import { Message } from '../src/models/message.js';
import { Notification } from '../src/models/notification.js';
import { setupTestApp, type TestHarness } from './helpers/app.js';
import { bearer, createTestTutor, createTestUser, loginAs, type ErrorBody } from './helpers/factories.js';

let t: TestHarness;
let adminToken: string;
let adminId: string;

beforeAll(async () => {
  t = await setupTestApp();
  adminId = (await createTestUser(t.deps, { username: 'as.admin', roles: ['admin'] })).id;
  adminToken = (await loginAs(t.adminApp, 'as.admin')).accessToken;
});

afterAll(async () => {
  await t.close();
});

const admin = {
  get: (p: string) => request(t.adminApp).get(`/api/v1${p}`).set('Authorization', bearer(adminToken)),
  post: (p: string, body: object = {}) => request(t.adminApp).post(`/api/v1${p}`).set('Authorization', bearer(adminToken)).send(body),
};
const as = (token: string) => ({
  get: (p: string) => request(t.app).get(`/api/v1${p}`).set('Authorization', bearer(token)),
  post: (p: string, body: object = {}) => request(t.app).post(`/api/v1${p}`).set('Authorization', bearer(token)).send(body),
});
const errorCode = (res: request.Response) => (res.body as ErrorBody).error.code;

describe('support inbox', () => {
  it('a student’s message waits in the inbox; an admin answers as SkillHive Support', async () => {
    const student = await createTestUser(t.deps, { username: 'as.student', fullName: 'Sam Student' });
    const token = (await loginAs(t.app, 'as.student')).accessToken;
    const opened = await as(token).post('/conversations', { type: 'support' });
    const conversationId = (opened.body as { conversation: { id: string } }).conversation.id;
    await as(token).post(`/conversations/${conversationId}/messages`, { clientId: 'c1', body: 'My top-up did not arrive.' }).expect(201);

    const inbox = (await admin.get('/admin/support/conversations').query({ unread: 'true' })).body as {
      items: { id: string; unread: number; student: { id: string; fullName: string }; lastMessage: { fromSupport: boolean; preview: string } }[];
      unreadConversations: number;
    };
    expect(inbox.unreadConversations).toBe(1);
    expect(inbox.items).toHaveLength(1);
    expect(inbox.items[0]).toMatchObject({
      id: conversationId,
      unread: 1,
      student: { id: student.id, fullName: 'Sam Student' },
      lastMessage: { fromSupport: false, preview: 'My top-up did not arrive.' },
    });
    expect(((await admin.get('/admin/support/conversations').query({ q: 'sam' })).body as { items: unknown[] }).items).toHaveLength(1);

    const reply = await admin.post(`/admin/support/conversations/${conversationId}/messages`, { clientId: 'r1', body: 'We checked: the Honey is in your wallet now.' });
    expect(reply.status).toBe(201);
    expect(reply.body).toMatchObject({ created: true, message: { fromSupport: true, body: 'We checked: the Honey is in your wallet now.' } });
    const retry = await admin.post(`/admin/support/conversations/${conversationId}/messages`, { clientId: 'r1', body: 'We checked: the Honey is in your wallet now.' });
    expect(retry.status).toBe(200);
    expect(retry.body).toMatchObject({ created: false });
    expect(await Message.countDocuments({ conversation: conversationId })).toBe(2);

    // Answering clears the inbox count; the student has one unread and a notification.
    expect(((await admin.get('/admin/support/conversations').query({ unread: 'true' })).body as { items: unknown[] }).items).toHaveLength(0);
    const chats = (await as(token).get('/conversations')).body as { conversations: { id: string; unread: number; title: string }[] };
    const chat = chats.conversations.find((c) => c.id === conversationId);
    expect(chat).toMatchObject({ unread: 1, title: 'SkillHive Support' });
    expect(await Notification.findOne({ user: student.id, type: 'support.reply' }).lean()).toMatchObject({
      title: 'SkillHive Support replied',
      data: { conversationId },
    });
    const thread = (await as(token).get(`/conversations/${conversationId}/messages`)).body as { items: { fromSupport: boolean }[] };
    expect(thread.items.map((m) => m.fromSupport)).toEqual([false, true]);

    // Reading marks the student's messages as seen.
    await as(token).post(`/conversations/${conversationId}/messages`, { clientId: 'c2', body: 'Thank you!' }).expect(201);
    expect((await admin.post(`/admin/support/conversations/${conversationId}/read`)).body).toMatchObject({ unread: 0 });
    const seen = await Message.findOne({ conversation: conversationId, clientId: 'c2' }).lean();
    expect(seen!.readBy.map(String)).toContain(adminId);
    const messages = (await admin.get(`/admin/support/conversations/${conversationId}/messages`)).body as { items: unknown[] };
    expect(messages.items).toHaveLength(3);
  });

  it('only support chats are in the inbox: a direct chat is not found', async () => {
    await createTestUser(t.deps, { username: 'as.a' });
    const b = await createTestUser(t.deps, { username: 'as.b' });
    const token = (await loginAs(t.app, 'as.a')).accessToken;
    const direct = await as(token).post('/conversations', { userId: b.id });
    const id = (direct.body as { conversation: { id: string } }).conversation.id;
    expect((await admin.get(`/admin/support/conversations/${id}/messages`)).status).toBe(404);
    expect((await admin.post(`/admin/support/conversations/${id}/messages`, { clientId: 'x', body: 'Hello' })).status).toBe(404);
  });
});

describe('announcements', () => {
  it('reach the chosen audience (one college if set), never staff or deactivated accounts', async () => {
    const learner = await createTestUser(t.deps, { username: 'an.learner' });
    const tutor = await createTestTutor(t.deps, { username: 'an.tutor' });
    const otherCollege = await createTestTutor(t.deps, { username: 'an.tutor.cba', extra: { college: 'CBA' } });
    const off = await createTestTutor(t.deps, { username: 'an.tutor.off', status: 'deactivated' });

    const body = { title: 'Exam week schedule', body: 'Sessions close at 6 PM this week.', audience: 'tutors', college: 'ccs' };
    expect((await admin.post('/admin/announcements/preview', body)).body).toEqual({ recipients: 1 });
    const sent = await admin.post('/admin/announcements', body);
    expect(sent.status).toBe(201);
    expect(sent.body).toMatchObject({ announcement: { title: 'Exam week schedule', audience: 'tutors', college: 'ccs', recipientCount: 1, sentBy: adminId } });

    const got = async (id: string) => Notification.countDocuments({ user: id, type: 'announcement' });
    expect(await got(tutor.id)).toBe(1);
    expect(await got(learner.id)).toBe(0);
    expect(await got(otherCollege.id)).toBe(0);
    expect(await got(off.id)).toBe(0);
    expect(await got(adminId)).toBe(0);

    // Learners: Apprentice Bees only.
    const learners = (await admin.post('/admin/announcements/preview', { title: 'For learners', body: 'Hello learners', audience: 'learners' })).body as {
      recipients: number;
    };
    const everyone = (await admin.post('/admin/announcements/preview', { title: 'For everyone', body: 'Hello everyone' })).body as { recipients: number };
    expect(everyone.recipients).toBeGreaterThan(learners.recipients);

    const list = (await admin.get('/admin/announcements')).body as { items: { id: string }[] };
    expect(list.items).toHaveLength(1);
    expect(await AuditLog.findOne({ action: 'announcement.sent' }).lean()).toMatchObject({ details: { audience: 'tutors', recipients: 1 } });
    expect(errorCode(await admin.post('/admin/announcements', { title: 'x', body: 'y' }))).toBe('validation_failed');
  });
});
