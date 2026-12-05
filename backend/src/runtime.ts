import { createServer, type Server } from 'node:http';
import { createApp } from './app.js';
import type { Deps } from './deps.js';
import { startJobs } from './jobs/scheduler.js';
import { attachSocketServer } from './realtime/socket.js';

export interface RunningApi {
  listeners: { name: 'public' | 'admin'; port: number; server: Server }[];
  /** Stops the jobs, the sockets and both listeners (not the database connection). */
  stop(): Promise<void>;
}

/**
 * Two listeners on localhost: Tailscale Funnel publishes the first, Tailscale Serve (tailnet-only)
 * the second, so admin routes are unreachable from the internet. Each has its own Socket.IO
 * server; the background jobs start once both are listening.
 */
export async function startApi(deps: Deps): Promise<RunningApi> {
  const { config, logger } = deps;
  const listeners: RunningApi['listeners'] = [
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
  return {
    listeners,
    async stop() {
      stopJobs();
      await deps.realtime.close();
      await Promise.all(listeners.map(({ server }) => new Promise((r) => server.close(r))));
    },
  };
}
