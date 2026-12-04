import { existsSync } from 'node:fs';
import type { Server } from 'node:http';
import { createApp } from './app.js';
import { ConfigError, loadConfig } from './config/env.js';
import { connectDatabase, disconnectDatabase } from './db/connect.js';
import { createLogger } from './lib/logger.js';

async function main(): Promise<void> {
  if (existsSync('.env')) process.loadEnvFile('.env');

  const config = loadConfig();
  const logger = createLogger(config);

  await connectDatabase(config.mongo.uri, logger);

  const app = createApp({ config, logger });
  const server: Server = app.listen(config.server.port, config.server.host, () => {
    logger.info(`SkillHive API listening on http://${config.server.host}:${config.server.port}`);
  });

  const shutdown = (signal: string) => {
    logger.info({ signal }, 'shutting down');
    server.close(() => {
      disconnectDatabase()
        .catch((err: unknown) => logger.error({ err }, 'error while disconnecting'))
        .finally(() => process.exit(0));
    });
    // Don't hang forever on open sockets.
    setTimeout(() => process.exit(1), 10_000).unref();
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
