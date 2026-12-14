/**
 * A throwaway SkillHive for developing the apps, with nothing to install: an in-memory MongoDB
 * replica set, the demo seed, and both listeners (public 4000, admin 4001). Everything is gone
 * when it stops (Ctrl+C).
 *
 *   npm run dev:memory
 *   npm run dev:memory -- --sunday                     the server's clock starts on the coming Sunday, 09:00 Manila
 *   npm run dev:memory -- --saturday                   ... on the coming Saturday, 10:00 Manila
 *   npm run dev:memory -- --now 2026-12-06T09:00:00+08:00
 *   npm run dev:memory -- --control-port 4199          lets a local test move the clock:
 *                                                      POST http://127.0.0.1:4199/clock {"advanceMinutes": 1440} or {"now": "..."}
 *   npm run dev:memory -- --fake-gcash                 top-ups work against a local test checkout (Authorize / Fail)
 *                                                      on --gcash-port (4002); no PayMongo account is used
 *   npm run dev:memory -- --livekit                    video calls use the LiveKit project in .env (reads LIVEKIT_* only)
 *   npm run dev:memory -- --host-name 10.0.2.2         the address the apps reach this PC by (the Android emulator's)
 *
 * It never reads the rest of .env (no PayMongo or real database keys): without --fake-gcash
 * top-ups are off, and without --livekit video calls are. Demo accounts all use the password
 * printed at the end.
 */
import { randomBytes } from 'node:crypto';
import { existsSync, readFileSync } from 'node:fs';
import { createServer, type Server } from 'node:http';
import { mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { parseArgs, parseEnv } from 'node:util';
import { MongoMemoryReplSet } from 'mongodb-memory-server';
import { loadConfig } from '../src/config/env.js';
import { connectDatabase, disconnectDatabase } from '../src/db/connect.js';
import { initModels } from '../src/db/models.js';
import { createDeps } from '../src/deps.js';
import { createLogger } from '../src/lib/logger.js';
import { seedDemo } from '../src/modules/demo/seed.js';
import { localDate, localParts, zonedDateTime } from '../src/modules/wallet/money.js';
import { startApi } from '../src/runtime.js';
import { DevGcash, startGcashPages } from './dev-gcash.js';

const TIMEZONE = 'Asia/Manila';
const DAY = 24 * 60 * 60_000;

/** The coming `weekday` (0 = Sunday) at `time` Manila (today, if that time is still ahead). */
function coming(now: Date, weekday: number, time: string): Date {
  for (let i = 0; i < 8; i++) {
    const day = new Date(now.getTime() + i * DAY);
    if (localParts(day, TIMEZONE).weekday === weekday) {
      const at = zonedDateTime(localDate(day, TIMEZONE), time, TIMEZONE);
      if (at > now) return at;
    }
  }
  throw new Error('No such day in the next week.');
}

/** The LiveKit settings from .env and nothing else (no database or PayMongo keys are read). */
function liveKitSettings(): Record<string, string> {
  if (!existsSync('.env')) throw new Error('--livekit needs LIVEKIT_URL, LIVEKIT_API_KEY and LIVEKIT_API_SECRET in backend/.env.');
  const all = parseEnv(readFileSync('.env', 'utf8'));
  const picked: Record<string, string> = {};
  for (const name of ['LIVEKIT_URL', 'LIVEKIT_API_KEY', 'LIVEKIT_API_SECRET', 'VIDEO_CALL_MAX_PEOPLE']) {
    const value = all[name]?.trim();
    if (value) picked[name] = value;
  }
  if (!picked['LIVEKIT_URL'] || !picked['LIVEKIT_API_KEY'] || !picked['LIVEKIT_API_SECRET']) {
    throw new Error('--livekit needs LIVEKIT_URL, LIVEKIT_API_KEY and LIVEKIT_API_SECRET in backend/.env.');
  }
  return picked;
}

/** A localhost-only endpoint that moves the server's clock, for end-to-end tests. */
function startClockControl(port: number, clock: { offsetMs: number }, now: () => Date): Server {
  const server = createServer((req, res) => {
    const reply = (status: number, body: unknown) => res.writeHead(status, { 'Content-Type': 'application/json' }).end(JSON.stringify(body));
    if (req.url !== '/clock') return reply(404, { error: 'not found' });
    if (req.method === 'GET') return reply(200, { now: now().toISOString() });
    if (req.method !== 'POST') return reply(405, { error: 'GET or POST' });
    let raw = '';
    req.on('data', (chunk: Buffer) => (raw += chunk.toString('utf8')));
    req.on('end', () => {
      try {
        const body = JSON.parse(raw || '{}') as { advanceMinutes?: unknown; now?: unknown };
        if (typeof body.advanceMinutes === 'number') clock.offsetMs += body.advanceMinutes * 60_000;
        else if (typeof body.now === 'string' && !Number.isNaN(Date.parse(body.now))) clock.offsetMs = Date.parse(body.now) - Date.now();
        else return reply(400, { error: 'Send {"advanceMinutes": n} or {"now": "<ISO date-time>"}.' });
        reply(200, { now: now().toISOString() });
      } catch {
        reply(400, { error: 'Send JSON.' });
      }
    });
  });
  server.listen(port, '127.0.0.1');
  return server;
}

async function main(): Promise<void> {
  const { values } = parseArgs({
    options: {
      now: { type: 'string' },
      sunday: { type: 'boolean', default: false },
      saturday: { type: 'boolean', default: false },
      'control-port': { type: 'string' },
      port: { type: 'string', default: '4000' },
      'admin-port': { type: 'string', default: '4001' },
      'fake-gcash': { type: 'boolean', default: false },
      'gcash-port': { type: 'string', default: '4002' },
      livekit: { type: 'boolean', default: false },
      'host-name': { type: 'string', default: 'localhost' },
    },
  });
  const host = values['host-name'];
  const clock = { offsetMs: 0 };
  if (values.now) {
    const at = new Date(values.now);
    if (Number.isNaN(at.getTime())) throw new Error('--now needs a date and time, e.g. 2026-12-06T09:00:00+08:00.');
    clock.offsetMs = at.getTime() - Date.now();
  } else if (values.sunday) {
    clock.offsetMs = coming(new Date(), 0, '09:00').getTime() - Date.now();
  } else if (values.saturday) {
    clock.offsetMs = coming(new Date(), 6, '10:00').getTime() - Date.now();
  }

  const replSet = await MongoMemoryReplSet.create({ replSet: { count: 1, storageEngine: 'wiredTiger' } });
  const uploadsDir = await mkdtemp(path.join(tmpdir(), 'skillhive-dev-uploads-'));
  // Published app builds go with the database rather than piling up in backend/releases.
  const releasesDir = await mkdtemp(path.join(tmpdir(), 'skillhive-dev-releases-'));
  const config = loadConfig({
    NODE_ENV: 'development',
    LOG_LEVEL: 'warn',
    PORT: values.port,
    ADMIN_PORT: values['admin-port'],
    PUBLIC_BASE_URL: `http://${host}:${values.port}`,
    MONGODB_URI: replSet.getUri('skillhive_dev_memory'),
    JWT_ACCESS_SECRET: randomBytes(32).toString('base64url'),
    BCRYPT_ROUNDS: '10',
    RATE_LIMIT_LOGIN_PER_15_MIN: '200',
    UPLOADS_DIR: uploadsDir,
    RELEASES_DIR: releasesDir,
    BUSINESS_TIMEZONE: TIMEZONE,
    ...(values.livekit ? liveKitSettings() : {}),
  });
  const gcash = values['fake-gcash'] ? new DevGcash(`http://${host}:${values['gcash-port']}`) : null;
  const deps = createDeps(config, createLogger(config), {
    now: () => new Date(Date.now() + clock.offsetMs),
    ...(gcash ? { paymongo: gcash } : {}),
  });

  await connectDatabase(config.mongo.uri, deps.logger);
  await initModels();
  const report = await seedDemo(deps);
  const api = await startApi(deps);
  const control = values['control-port'] ? startClockControl(Number(values['control-port']), clock, deps.now) : null;
  const gcashPages = gcash ? startGcashPages(Number(values['gcash-port']), gcash) : null;

  console.log('SkillHive dev server (in-memory database; everything is deleted when it stops)');
  console.log(`  public API  http://127.0.0.1:${config.server.port}/api/v1`);
  console.log(`  admin API   http://127.0.0.1:${config.server.adminPort}/api/v1`);
  if (clock.offsetMs !== 0) {
    console.log(`  server clock ${localDate(deps.now(), TIMEZONE)} ${localParts(deps.now(), TIMEZONE).time} Manila (shifted)`);
  }
  if (control) console.log(`  clock control http://127.0.0.1:${values['control-port']}/clock`);
  console.log(`  GCash top-ups ${gcash ? `test checkout at http://${host}:${values['gcash-port']} (no real money)` : 'off (add --fake-gcash)'}`);
  console.log(`  video calls   ${deps.video ? `LiveKit at ${deps.video.url}` : 'off (add --livekit)'}`);
  console.log(`  demo password for every account: ${report.password}`);
  for (const a of report.accounts) console.log(`    ${a.username.padEnd(18)} ${a.note}`);
  console.log('Press Ctrl+C to stop.');

  let stopping = false;
  const shutdown = () => {
    if (stopping) return;
    stopping = true;
    setTimeout(() => process.exit(1), 10_000).unref();
    control?.close();
    gcashPages?.close();
    api
      .stop()
      .then(() => disconnectDatabase())
      .then(() => replSet.stop())
      .then(() => rm(uploadsDir, { recursive: true, force: true, maxRetries: 5 }))
      .then(() => rm(releasesDir, { recursive: true, force: true, maxRetries: 5 }))
      .catch((err: unknown) => console.error(err))
      .finally(() => process.exit(0));
  };
  process.on('SIGINT', shutdown);
  process.on('SIGTERM', shutdown);
}

main().catch((err: unknown) => {
  console.error(err instanceof Error ? err.message : err);
  process.exit(1);
});
