import { createServer, type Server } from 'node:http';
import type { AddressInfo } from 'node:net';
import { io as connect, type Socket } from 'socket.io-client';
import request from 'supertest';
import { afterAll, afterEach, beforeAll, describe, expect, it } from 'vitest';
import { attachSocketServer } from '../src/realtime/socket.js';
import { setupTestApp, type TestHarness } from './helpers/app.js';
import { bearer, createTestUser, loginAs } from './helpers/factories.js';

let t: TestHarness;
let publicUrl: string;
let adminUrl: string;
const servers: Server[] = [];
const sockets: Socket[] = [];

async function listen(audience: 'app' | 'admin'): Promise<string> {
  const server = createServer(audience === 'app' ? t.app : t.adminApp);
  t.deps.realtime.attach(attachSocketServer(server, t.deps, audience));
  await new Promise<void>((resolve) => server.listen(0, '127.0.0.1', resolve));
  servers.push(server);
  return `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
}

beforeAll(async () => {
  t = await setupTestApp();
  publicUrl = await listen('app');
  adminUrl = await listen('admin');
});

afterEach(() => {
  for (const s of sockets.splice(0)) s.disconnect();
});

afterAll(async () => {
  await t.close(); // closes the Socket.IO servers, which close their HTTP servers
});

function open(url: string, token?: string): Socket {
  const socket = connect(url, { auth: token ? { token } : {}, transports: ['websocket'], reconnection: false });
  sockets.push(socket);
  return socket;
}

function connected(socket: Socket): Promise<void> {
  return new Promise((resolve, reject) => {
    socket.once('connect', () => resolve());
    socket.once('connect_error', (err) => reject(err));
  });
}

function refused(socket: Socket): Promise<{ message: string; code?: string }> {
  return new Promise((resolve, reject) => {
    socket.once('connect', () => reject(new Error('should not connect')));
    socket.once('connect_error', (err: Error & { data?: { code?: string } }) => resolve({ message: err.message, code: err.data?.code }));
  });
}

describe('Socket.IO auth', () => {
  it('refuses a connection without a valid token', async () => {
    expect(await refused(open(publicUrl))).toMatchObject({ code: 'unauthorized' });
    expect(await refused(open(publicUrl, 'garbage'))).toMatchObject({ code: 'unauthorized' });
  });

  it('accepts a signed-in user and delivers events sent to that user', async () => {
    const { id } = await createTestUser(t.deps, { username: 'rt.user' });
    const { accessToken } = await loginAs(t.app, 'rt.user');
    const socket = open(publicUrl, accessToken);
    await connected(socket);

    const received = new Promise((resolve) => socket.once('notification:new', resolve));
    t.deps.realtime.toUser(id, 'notification:new', { title: 'Welcome to the hive' });
    expect(await received).toEqual({ title: 'Welcome to the hive' });
  });

  it('keeps learners off the admin listener and lets admins in', async () => {
    await createTestUser(t.deps, { username: 'rt.admin', roles: ['admin'] });
    await createTestUser(t.deps, { username: 'rt.learner' });
    const learner = await loginAs(t.app, 'rt.learner');
    expect(await refused(open(adminUrl, learner.accessToken))).toMatchObject({ code: 'unauthorized' });

    const admin = await loginAs(t.adminApp, 'rt.admin');
    const socket = open(adminUrl, admin.accessToken);
    await connected(socket);
    const received = new Promise((resolve) => socket.once('cashout:new', resolve));
    t.deps.realtime.toAdmins('cashout:new', { honey: 150 });
    expect(await received).toEqual({ honey: 150 });
  });

  it('drops open sockets when the password changes', async () => {
    await createTestUser(t.deps, { username: 'rt.pw' });
    const { accessToken } = await loginAs(t.app, 'rt.pw');
    const socket = open(publicUrl, accessToken);
    await connected(socket);

    const dropped = new Promise((resolve) => socket.once('disconnect', resolve));
    const res = await request(t.app)
      .post('/api/v1/auth/change-password')
      .set('Authorization', bearer(accessToken))
      .send({ currentPassword: 'honeybee123', newPassword: 'newHoney456' });
    expect(res.status).toBe(200);
    expect(await dropped).toBe('io server disconnect');
    // The old token can't reconnect.
    expect(await refused(open(publicUrl, accessToken))).toMatchObject({ code: 'unauthorized' });
  });
});
