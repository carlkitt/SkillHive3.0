import { createServer, type Server } from 'node:http';
import type { AddressInfo } from 'node:net';
import { Types } from 'mongoose';
import { io as connect, type Socket } from 'socket.io-client';
import request from 'supertest';
import { afterAll, afterEach, beforeAll, describe, expect, it } from 'vitest';
import { Conversation } from '../src/models/conversation.js';
import { Message } from '../src/models/message.js';
import { attachSocketServer } from '../src/realtime/socket.js';
import { setupTestApp, type TestHarness } from './helpers/app.js';
import { bearer, createTestTutor, createTestUser, loginAs, type ErrorBody } from './helpers/factories.js';

let t: TestHarness;
let url: string;
const servers: Server[] = [];
const sockets: Socket[] = [];
const id: Record<string, string> = {};
const token: Record<string, string> = {};

beforeAll(async () => {
  t = await setupTestApp();
  const server = createServer(t.app);
  t.deps.realtime.attach(attachSocketServer(server, t.deps, 'app'));
  await new Promise<void>((resolve) => server.listen(0, '127.0.0.1', resolve));
  servers.push(server);
  url = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;

  id['maria'] = (await createTestTutor(t.deps, { username: 'ch.maria', fullName: 'Maria Santos' })).id;
  id['miguel'] = (await createTestUser(t.deps, { username: 'ch.miguel', fullName: 'Miguel Santos' })).id;
  id['eve'] = (await createTestUser(t.deps, { username: 'ch.eve', fullName: 'Eve Outsider' })).id;
  id['ana'] = (await createTestUser(t.deps, { username: 'ch.ana', fullName: 'Ana Lopez' })).id;
  id['admin'] = (await createTestUser(t.deps, { username: 'ch.admin', roles: ['admin'] })).id;
  for (const name of ['maria', 'miguel', 'eve', 'ana']) token[name] = (await loginAs(t.app, `ch.${name}`)).accessToken;
});

afterEach(async () => {
  for (const s of sockets.splice(0)) s.disconnect();
  await new Promise((r) => setTimeout(r, 100)); // let the server see them go (online counts)
});

afterAll(async () => {
  await t.close();
});

const as = (who: string) => {
  const auth = bearer(token[who]!);
  return {
    get: (path: string) => request(t.app).get(`/api/v1${path}`).set('Authorization', auth),
    post: (path: string, body: object = {}) => request(t.app).post(`/api/v1${path}`).set('Authorization', auth).send(body),
  };
};
const errorCode = (res: request.Response) => (res.body as ErrorBody).error?.code;

interface ConversationBody {
  conversation: { id: string; type: string; title: string; unread: number; with: { id: string } | null };
}
interface MessageBody {
  message: { id: string; body: string; senderId: string; readBy: string[]; kind: string; sessionRequest?: { status: string } };
}

let clientCounter = 0;
const send = (who: string, conversationId: string, body: object) => {
  clientCounter += 1;
  return as(who).post(`/conversations/${conversationId}/messages`, { clientId: `c-${clientCounter}`, ...body });
};

async function openChat(a: string, b: string): Promise<string> {
  const res = await as(a).post('/conversations', { userId: id[b] });
  expect([200, 201]).toContain(res.status);
  return (res.body as ConversationBody).conversation.id;
}

function socketFor(who: string): Promise<Socket> {
  const socket = connect(url, { auth: { token: token[who] }, transports: ['websocket'], reconnection: false });
  sockets.push(socket);
  return new Promise((resolve, reject) => {
    socket.once('connect', () => resolve(socket));
    socket.once('connect_error', reject);
  });
}

const next = <T>(socket: Socket, event: string) => new Promise<T>((resolve) => socket.once(event, resolve));

describe('conversations', () => {
  it('one direct chat per pair, whoever opens it', async () => {
    const res = await as('miguel').post('/conversations', { userId: id['maria'] });
    expect(res.status).toBe(201);
    expect(res.body).toMatchObject({ conversation: { type: 'direct', title: 'Maria Santos', with: { id: id['maria'] }, unread: 0 } });
    const again = await as('maria').post('/conversations', { userId: id['miguel'] });
    expect(again.status).toBe(200);
    expect((again.body as ConversationBody).conversation.id).toBe((res.body as ConversationBody).conversation.id);

    expect(errorCode(await as('miguel').post('/conversations', { userId: id['miguel'] }))).toBe('cant_message_yourself');
    expect((await as('miguel').post('/conversations', { userId: id['admin'] })).status).toBe(404); // staff-only accounts
    expect((await as('miguel').post('/conversations', { userId: String(new Types.ObjectId()) })).status).toBe(404);
  });

  it('messages: saved, pushed, counted unread, and a retry is not sent twice', async () => {
    const chat = await openChat('ana', 'maria');
    const mariaSocket = await socketFor('maria');
    const pushed = next<{ conversationId: string; message: { body: string } }>(mariaSocket, 'message:new');

    const first = await as('ana').post(`/conversations/${chat}/messages`, { clientId: 'ana-1', body: 'Hi Maria! Ready for Java on Tuesday?' });
    expect(first.status).toBe(201);
    expect(await pushed).toMatchObject({ conversationId: chat, message: { body: 'Hi Maria! Ready for Java on Tuesday?' } });

    // The phone lost signal and sent it again.
    const retry = await as('ana').post(`/conversations/${chat}/messages`, { clientId: 'ana-1', body: 'Hi Maria! Ready for Java on Tuesday?' });
    expect(retry.status).toBe(200);
    expect((retry.body as MessageBody).message.id).toBe((first.body as MessageBody).message.id);
    expect(await Message.countDocuments({ conversation: chat })).toBe(1);

    await send('ana', chat, { body: 'Can we also go over arrays?' });
    const list = await as('maria').get('/conversations');
    expect((list.body as { conversations: ConversationBody['conversation'][] }).conversations[0]).toMatchObject({
      id: chat,
      unread: 2,
      lastMessage: { preview: 'Can we also go over arrays?', senderId: id['ana'] },
    });
    expect(((await as('ana').get('/conversations')).body as { conversations: { unread: number }[] }).conversations[0]!.unread).toBe(0);

    expect(errorCode(await send('ana', chat, { body: '   ' }))).toBe('validation_failed');
  });

  it('read receipts: "Seen" for the sender, unread back to 0', async () => {
    const chat = await openChat('miguel', 'ana');
    const sent = await send('miguel', chat, { body: 'Are you in the Java class too?' });
    const miguelSocket = await socketFor('miguel');
    const seen = next<{ conversationId: string; userId: string }>(miguelSocket, 'message:read');

    const res = await as('ana').post(`/conversations/${chat}/read`);
    expect(res.body).toMatchObject({ unread: 0 });
    expect(await seen).toMatchObject({ conversationId: chat, userId: id['ana'] });

    const messages = await as('miguel').get(`/conversations/${chat}/messages`);
    const items = (messages.body as { items: MessageBody['message'][] }).items;
    expect(items.find((m) => m.id === (sent.body as MessageBody).message.id)?.readBy).toEqual([id['ana']]);
  });

  it('pages back through older messages, oldest first on each page', async () => {
    const chat = await openChat('maria', 'eve');
    for (let i = 1; i <= 5; i++) await send(i % 2 ? 'maria' : 'eve', chat, { body: `message ${i}` });
    const newest = (await as('eve').get(`/conversations/${chat}/messages?limit=2`)).body as { items: { id: string; body: string }[]; hasMore: boolean };
    expect(newest.items.map((m) => m.body)).toEqual(['message 4', 'message 5']);
    expect(newest.hasMore).toBe(true);
    const older = (await as('eve').get(`/conversations/${chat}/messages?limit=10&before=${newest.items[0]!.id}`)).body as {
      items: { body: string }[];
      hasMore: boolean;
    };
    expect(older.items.map((m) => m.body)).toEqual(['message 1', 'message 2', 'message 3']);
    expect(older.hasMore).toBe(false);
  });
});

describe('privacy', () => {
  it('someone outside a conversation can’t read it, write to it or mark it read', async () => {
    const chat = await openChat('miguel', 'maria');
    const secret = await send('miguel', chat, { body: 'my secret study plan' });
    const unreadBefore = (await Conversation.findById(chat).lean())!.unread;

    expect((await as('eve').get(`/conversations/${chat}/messages`)).status).toBe(404);
    expect((await send('eve', chat, { body: 'let me in' })).status).toBe(404);
    expect((await as('eve').post(`/conversations/${chat}/read`)).status).toBe(404);
    const list = (await as('eve').get('/conversations')).body as { conversations: { id: string }[] };
    expect(list.conversations.map((c) => c.id)).not.toContain(chat);

    // Guessing IDs doesn't help, and nothing changed.
    expect((await as('eve').get(`/conversations/${String(new Types.ObjectId())}/messages`)).status).toBe(404);
    expect(await Message.countDocuments({ conversation: chat })).toBe(1);
    expect((await Conversation.findById(chat).lean())!.unread).toEqual(unreadBefore);
    expect((await Message.findById((secret.body as MessageBody).message.id).lean())!.readBy.map(String)).toEqual([id['miguel']]);
    // Nor can anyone answer a session request in someone else's chat.
    const request = await send('miguel', chat, { sessionRequest: { topic: 'Arrays and loops' } });
    expect((await as('eve').post(`/messages/${(request.body as MessageBody).message.id}/session-request`, { action: 'accept' })).status).toBe(404);
  });

  it('a reused clientId never hands back a message from another chat', async () => {
    const withAna = await openChat('miguel', 'ana');
    const withEve = await openChat('miguel', 'eve');
    await as('miguel').post(`/conversations/${withAna}/messages`, { clientId: 'shared-id', body: 'private to Ana' });
    const reused = await as('miguel').post(`/conversations/${withEve}/messages`, { clientId: 'shared-id', body: 'hello Eve' });
    expect(errorCode(reused)).toBe('client_id_reused');
    expect(JSON.stringify(reused.body)).not.toContain('private to Ana');
    // clientIds are per sender: Eve can use the same one.
    const eves = await as('eve').post(`/conversations/${withEve}/messages`, { clientId: 'shared-id', body: 'hi Miguel' });
    expect(eves.status).toBe(201);
  });
});

describe('session requests', () => {
  it('a card the tutor accepts or declines, once', async () => {
    const chat = await openChat('ana', 'maria');
    const card = await send('ana', chat, { sessionRequest: { topic: 'Arrays and loops', preferredTime: 'Thu, Dec 10, evening' } });
    expect(card.status).toBe(201);
    expect(card.body).toMatchObject({ message: { kind: 'session_request', sessionRequest: { topic: 'Arrays and loops', status: 'pending' } } });
    const messageId = (card.body as MessageBody).message.id;

    expect(errorCode(await as('ana').post(`/messages/${messageId}/session-request`, { action: 'accept' }))).toBe('own_request');
    const accepted = await as('maria').post(`/messages/${messageId}/session-request`, { action: 'accept' });
    expect(accepted.body).toMatchObject({ message: { sessionRequest: { status: 'accepted' } } });
    expect(errorCode(await as('maria').post(`/messages/${messageId}/session-request`, { action: 'decline' }))).toBe('request_answered');

    // Only tutors get session requests.
    const learners = await openChat('ana', 'miguel');
    expect(errorCode(await send('ana', learners, { sessionRequest: { topic: 'Help?' } }))).toBe('not_a_tutor');
  });
});

describe('Chat with SkillHive', () => {
  it('opens one support conversation per user and alerts the admins', async () => {
    const res = await as('miguel').post('/conversations', { type: 'support' });
    expect(res.status).toBe(201);
    expect(res.body).toMatchObject({ conversation: { type: 'support', title: 'SkillHive Support', with: null } });
    const chat = (res.body as ConversationBody).conversation.id;
    expect(((await as('miguel').post('/conversations', { type: 'support' })).body as ConversationBody).conversation.id).toBe(chat);

    await send('miguel', chat, { body: 'My top-up hasn’t arrived.' });
    expect((await Conversation.findById(chat).lean())!.unread).toMatchObject({ support: 1 });
    expect((await as('eve').get(`/conversations/${chat}/messages`)).status).toBe(404);
  });
});

describe('live: typing and the online dot', () => {
  it('relays typing only to the other participant', async () => {
    const chat = await openChat('miguel', 'maria');
    const [miguel, maria, eve] = await Promise.all([socketFor('miguel'), socketFor('maria'), socketFor('eve')]);
    let eveHeard = false;
    eve.on('typing', () => (eveHeard = true));

    const typing = next<{ conversationId: string; userId: string }>(maria, 'typing');
    miguel.emit('typing', { conversationId: chat });
    expect(await typing).toEqual({ conversationId: chat, userId: id['miguel'] });

    // Eve isn't in the chat: her "typing" goes nowhere.
    let mariaHeard = false;
    maria.on('typing', () => (mariaHeard = true));
    eve.emit('typing', { conversationId: chat });
    eve.emit('typing', { conversationId: 'not-an-id' });
    await new Promise((r) => setTimeout(r, 200));
    expect(mariaHeard).toBe(false);
    expect(eveHeard).toBe(false);
  });

  it('shows who is online, and tells chat partners when that changes', async () => {
    await openChat('ana', 'eve');
    const ana = await socketFor('ana');
    const list = (await as('ana').get('/conversations')).body as { conversations: { with: { id: string } | null; online: boolean }[] };
    expect(list.conversations.find((c) => c.with?.id === id['eve'])?.online).toBe(false);

    const cameOnline = next<{ userId: string; online: boolean }>(ana, 'presence');
    const eve = await socketFor('eve');
    expect(await cameOnline).toEqual({ userId: id['eve'], online: true });
    const now = (await as('ana').get('/conversations')).body as { conversations: { with: { id: string } | null; online: boolean }[] };
    expect(now.conversations.find((c) => c.with?.id === id['eve'])?.online).toBe(true);

    // A second device doesn't change anything; closing the last one does.
    const eve2 = await socketFor('eve');
    const wentOffline = next<{ userId: string; online: boolean }>(ana, 'presence');
    eve.disconnect();
    eve2.disconnect();
    expect(await wentOffline).toEqual({ userId: id['eve'], online: false });
  });
});
