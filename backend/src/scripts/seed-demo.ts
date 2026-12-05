/**
 * Fills an empty development database with the demo: categories, roster, an admin, tutors and
 * learners, sessions with past and upcoming classes, reviews, Honey, points, the shop, chats and
 * sign-ups waiting for review. Every demo account uses the same password (printed at the end).
 *
 *   npm run seed:demo
 *
 * It refuses with NODE_ENV=production and on a database that already has SkillHive data:
 * point MONGODB_URI at a new database name to seed again.
 */
import { existsSync } from 'node:fs';
import mongoose from 'mongoose';
import { loadConfig } from '../config/env.js';
import { connectDatabase, disconnectDatabase } from '../db/connect.js';
import { initModels } from '../db/models.js';
import { createDeps } from '../deps.js';
import { createLogger } from '../lib/logger.js';
import { seedDemo } from '../modules/demo/seed.js';

async function main(): Promise<void> {
  if (existsSync('.env')) process.loadEnvFile('.env');
  const config = loadConfig();
  const deps = createDeps(config, createLogger({ ...config, logLevel: 'warn' }));
  await connectDatabase(config.mongo.uri, deps.logger);
  try {
    const { host, port, name } = mongoose.connection;
    console.log(`Seeding the demo into ${host}:${port}/${name} ...`);
    await initModels();
    const report = await seedDemo(deps);

    console.log('Done.');
    console.log();
    console.log(`Created: ${Object.entries(report.counts).map(([k, v]) => `${k} ${v}`).join(', ')}`);
    console.log();
    console.log(`Demo accounts (password for all: ${report.password}):`);
    for (const a of report.accounts) console.log(`  ${a.username.padEnd(18)} ${a.fullName.padEnd(18)} ${a.note}`);
    console.log();
    console.log(`Sign-ups waiting for review: ${report.pendingSignUps.join(', ')}`);
  } finally {
    await deps.realtime.close();
    await disconnectDatabase();
  }
}

main().catch((err: unknown) => {
  console.error(err instanceof Error ? err.message : err);
  process.exit(1);
});
