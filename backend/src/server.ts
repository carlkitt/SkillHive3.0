import { existsSync } from 'node:fs';
import { ConfigError, loadConfig } from './config/env.js';
import { connectDatabase, disconnectDatabase } from './db/connect.js';
import { initModels } from './db/models.js';
import { createDeps } from './deps.js';
import { createLogger } from './lib/logger.js';
import { ensureDefaultMissions } from './modules/gamification/missions.service.js';
import { backfillPosts } from './modules/social/feed.service.js';
import { startApi } from './runtime.js';

async function main(): Promise<void> {
  if (existsSync('.env')) process.loadEnvFile('.env');

  const config = loadConfig();
  const logger = createLogger(config);
  const deps = createDeps(config, logger);

  await connectDatabase(config.mongo.uri, logger);
  await initModels();
  await ensureDefaultMissions();
  // Sessions that had times before the feed existed go into it (FEED_PLAN).
  const posted = await backfillPosts();
  if (posted > 0) logger.info({ posted }, 'added existing sessions to the feed');

  const api = await startApi(deps);
  if (!deps.paymongo) logger.warn('PAYMONGO_SECRET_KEY is not set: GCash top-ups are off');

  let stopping = false;
  const shutdown = (signal: string) => {
    if (stopping) return;
    stopping = true;
    logger.info({ signal }, 'shutting down');
    // Don't hang forever on open sockets.
    setTimeout(() => process.exit(1), 10_000).unref();
    api
      .stop()
      .then(() => disconnectDatabase())
      .catch((err: unknown) => logger.error({ err }, 'error while shutting down'))
      .finally(() => process.exit(0));
  };
  process.on('SIGINT', () => shutdown('SIGINT'));
  process.on('SIGTERM', () => shutdown('SIGTERM'));
}

main().catch((err: unknown) => {
  if (err instanceof ConfigError) {
    console.error(err.message);
  } else {
    console.error('SkillHive API failed to start:', err);
  }
  process.exit(1);
});
