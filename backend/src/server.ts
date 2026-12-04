import { existsSync } from 'node:fs';
import { createServer, type Server } from 'node:http';
import { createApp } from './app.js';
import { ConfigError, loadConfig } from './config/env.js';
import { connectDatabase, disconnectDatabase } from './db/connect.js';
import { initModels } from './db/models.js';
import { createDeps } from './deps.js';
import { startJobs } from './jobs/scheduler.js';
import { createLogger } from './lib/logger.js';
import { ensureDefaultMissions } from './modules/gamification/missions.service.js';
import { attachSocketServer } from './realtime/socket.js';

async function main(): Promise<void> {
  if (existsSync('.env')) process.loadEnvFile('.env');

  const config = loadConfig();
  const logger = createLogger(config);
  const deps = createDeps(config, logger);

  await connectDatabase(config.mongo.uri, logger);
  await initModels();
  await ensureDefaultMissions();

  // Two listeners on localhost: Tailscale Funnel publishes the first, Tailscale Serve
  // (tailnet-only) the second, so admin routes are unreachable from the internet.
  const listeners: { name: string; port: number; server: Server }[] = [
    { name: 'public', port: config.server.port, server: createServer(createApp({ deps, audience: 'app' })) },
    { name: 'admin', port: config.server.adminPort, server: createServer(createApp({ deps, audience: 'admin' })) },
  ];
  deps.realtime.attach(attachSocketServer(listeners[0]!.server, deps, 'app'));
  deps.realtime.attach(attachSocketServer(listeners[1]!.server, deps, 'admin'));

  await Promise.all(
    listeners.map(
      ({ name, port, server }) =>
        new Promise<void>((resolve, reject) => {
          server.once('error', reject);
          server.listen(port, config.server.host, () => {
            logger.info(`SkillHive ${name} API listening on http://${config.server.host}:${port}`);
            resolve();
          });
        }),
    ),
  );

  const stopJobs = startJobs(deps);
  if (!deps.paymongo) logger.warn('PAYMONGO_SECRET_KEY is not set: GCash top-ups are off');

  let stopping = false;
  const shutdown = (signal: string) => {
    if (stopping) return;
    stopping = true;
    logger.info({ signal }, 'shutting down');
    // Don't hang forever on open sockets.
    setTimeout(() => process.exit(1), 10_000).unref();
    stopJobs();
    deps.realtime
      .close()
      .then(() => Promise.all(listeners.map(({ server }) => new Promise((r) => server.close(r)))))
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
