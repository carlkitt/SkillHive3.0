import { mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import type { Express } from 'express';
import mongoose from 'mongoose';
import { createApp } from '../../src/app.js';
import type { Config } from '../../src/config/env.js';
import { connectDatabase, disconnectDatabase } from '../../src/db/connect.js';
import { initModels } from '../../src/db/models.js';
import { createDeps, type Deps } from '../../src/deps.js';
import { createLogger } from '../../src/lib/logger.js';
import { ensureDefaultMissions } from '../../src/modules/gamification/missions.service.js';
import { testConfig } from './config.js';
import { testDatabaseUri } from './mongo.js';

/**
 * The server's clock for tests: real time plus an offset that tests move forward.
 * (It starts at real time because MongoDB's TTL monitor deletes "expired" rows by real time.)
 */
export class TestClock {
  private offsetMs = 0;
  now = (): Date => new Date(Date.now() + this.offsetMs);
  advance(ms: number): void {
    this.offsetMs += ms;
  }
  advanceMinutes(minutes: number): void {
    this.advance(minutes * 60_000);
  }
  advanceDays(days: number): void {
    this.advance(days * 24 * 60 * 60_000);
  }
}

export interface TestHarness {
  config: Config;
  deps: Deps;
  clock: TestClock;
  /** The public listener's app. */
  app: Express;
  /** The tailnet-only admin listener's app. */
  adminApp: Express;
  uploadsDir: string;
  /** Published app builds (RELEASES_DIR). */
  releasesDir: string;
  close(): Promise<void>;
}

/** Connects to a fresh database, creates collections and indexes, and builds both apps. */
export async function setupTestApp(
  envOverrides: Record<string, string> = {},
  databaseUri: string = testDatabaseUri(),
  depsOverrides: Partial<Deps> = {},
): Promise<TestHarness> {
  const uploadsDir = await mkdtemp(path.join(tmpdir(), 'skillhive-uploads-'));
  const releasesDir = await mkdtemp(path.join(tmpdir(), 'skillhive-releases-'));
  const config = testConfig({ UPLOADS_DIR: uploadsDir, RELEASES_DIR: releasesDir, ...envOverrides });
  const clock = new TestClock();
  const deps = createDeps(config, createLogger(config), { now: clock.now, ...depsOverrides });

  await connectDatabase(databaseUri);
  await initModels();
  await ensureDefaultMissions();

  return {
    config,
    deps,
    clock,
    app: createApp({ deps, audience: 'app' }),
    adminApp: createApp({ deps, audience: 'admin' }),
    uploadsDir,
    releasesDir,
    async close() {
      await deps.realtime.close();
      await mongoose.connection.dropDatabase();
      await disconnectDatabase();
      await rm(uploadsDir, { recursive: true, force: true, maxRetries: 5 });
      await rm(releasesDir, { recursive: true, force: true, maxRetries: 5 });
    },
  };
}
