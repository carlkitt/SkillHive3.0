import type { Config } from './config/env.js';
import type { Logger } from './lib/logger.js';
import { FileStorage } from './modules/files/storage.js';
import { createPaymongoClient, type PaymongoClient } from './modules/wallet/paymongo.js';
import { Realtime } from './realtime/realtime.js';

/** What every module receives. `now` is injectable so tests can move the clock. */
export interface Deps {
  config: Config;
  logger: Logger;
  now: () => Date;
  storage: FileStorage;
  realtime: Realtime;
  /** Null when PAYMONGO_SECRET_KEY isn't set (development without keys): top-ups are off. */
  paymongo: PaymongoClient | null;
}

/** Which app a request or token belongs to: the SkillHive app (Funnel) or the admin app (tailnet). */
export type Audience = 'app' | 'admin';

export function createDeps(config: Config, logger: Logger, overrides: Partial<Deps> = {}): Deps {
  return {
    config,
    logger,
    now: () => new Date(),
    storage: new FileStorage(config.uploadsDir),
    realtime: new Realtime(),
    paymongo: config.paymongo.secretKey ? createPaymongoClient(config.paymongo.secretKey) : null,
    ...overrides,
  };
}
