import cors from 'cors';
import express, { type ErrorRequestHandler, type RequestHandler } from 'express';
import helmet from 'helmet';
import mongoose from 'mongoose';
import multer from 'multer';
import { pinoHttp } from 'pino-http';
import { ZodError } from 'zod';
import type { Audience, Deps } from './deps.js';
import { createAuthGuards } from './http/auth-guard.js';
import { createRateLimits } from './http/rate-limit.js';
import { Routes, type RouteInfo } from './http/routes.js';
import { MAX_UPLOAD_BYTES } from './http/upload.js';
import { AppError } from './lib/errors.js';
import type { Logger } from './lib/logger.js';
import { registerAuthRoutes } from './modules/auth/auth.routes.js';
import { registerBookingRoutes } from './modules/bookings/bookings.routes.js';
import { registerCatalogRoutes } from './modules/catalog/catalog.routes.js';
import { registerChatRoutes } from './modules/chat/chat.routes.js';
import { registerFileRoutes } from './modules/files/files.routes.js';
import { registerGamificationRoutes } from './modules/gamification/gamification.routes.js';
import { registerAdminRoutes } from './modules/admin/admin.routes.js';
import { registerLiveRoutes } from './modules/live/live.routes.js';
import { registerNotificationRoutes } from './modules/notifications/notifications.routes.js';
import { registerRegistrationRoutes } from './modules/registrations/registrations.routes.js';
import { registerReviewRoutes } from './modules/reviews/reviews.routes.js';
import { registerSocialRoutes } from './modules/social/social.routes.js';
import { registerTutorRoutes } from './modules/tutor/tutor.routes.js';
import { registerUpdateRoutes } from './modules/updates/updates.routes.js';
import { registerUserRoutes } from './modules/users/users.routes.js';
import { registerPaymentPages } from './modules/wallet/payment-pages.js';
import { registerWalletRoutes } from './modules/wallet/wallet.routes.js';
import { APP_VERSION } from './version.js';

export interface AppOptions {
  deps: Deps;
  /** app: the public listener (Tailscale Funnel) · admin: the tailnet-only listener. */
  audience: Audience;
}

// Defence in depth: these never leave the API, even if a handler sends a raw document by mistake.
const SECRET_KEYS = new Set(['passwordHash', 'tokenHash']);
const stripSecrets = (key: string, value: unknown) => (SECRET_KEYS.has(key) ? undefined : value);

/** Builds one listener's app. Each listener has its own route table, guards and rate limits. */
export function createApp({ deps, audience }: AppOptions): express.Express {
  const { config, logger } = deps;
  const app = express();

  app.disable('x-powered-by');
  // Requests arrive through Tailscale Funnel / Serve on this machine.
  app.set('trust proxy', 'loopback');
  app.set('json replacer', stripSecrets);
  app.use(helmet());
  // Phones and desktop apps aren't browsers, so CORS only opens for origins listed in CORS_ORIGINS.
  app.use(cors({ origin: config.server.corsOrigins.length > 0 ? config.server.corsOrigins : false }));
  app.use(pinoHttp({ logger, autoLogging: { ignore: (req) => req.url === '/health' } }));
  // PayMongo webhook and the GCash return page: before the JSON parser (the webhook needs raw bytes).
  if (audience === 'app') registerPaymentPages(app, deps);
  app.use(express.json({ limit: '1mb' }));

  app.get('/health', (_req, res) => {
    res.json({ status: 'ok', version: APP_VERSION, time: deps.now().toISOString() });
  });

  const registry: RouteInfo[] = [];
  app.locals['routes'] = registry;
  const limits = createRateLimits(config);
  const routes = new Routes('/api/v1', registry, createAuthGuards(deps, audience));

  registerAuthRoutes(deps, routes, audience, limits);
  registerUserRoutes(deps, routes, audience);
  registerFileRoutes(deps, routes, audience);
  // The bell: in both apps (admins get cash-out alerts and the Sunday payout list).
  registerNotificationRoutes(deps, routes);
  // App updates: offered on the public listener, published on the admin one.
  registerUpdateRoutes(deps, routes, audience);
  if (audience === 'app') {
    registerRegistrationRoutes(deps, routes, limits);
    registerCatalogRoutes(deps, routes);
    registerTutorRoutes(deps, routes);
    registerWalletRoutes(deps, routes, limits);
    registerBookingRoutes(deps, routes);
    registerReviewRoutes(deps, routes);
    registerSocialRoutes(deps, routes, limits);
    registerChatRoutes(deps, routes);
    registerGamificationRoutes(deps, routes);
    registerLiveRoutes(deps, routes);
  } else {
    registerAdminRoutes(deps, routes);
  }

  app.use('/api/v1', limits.api, routes.router);

  app.use(notFoundHandler);
  app.use(errorHandler(logger));

  return app;
}

/** Every route this app registered, with its access level (for the route-table auth test). */
export function routeTable(app: express.Express): RouteInfo[] {
  return (app.locals as { routes: RouteInfo[] }).routes;
}

const notFoundHandler: RequestHandler = (req, res) => {
  res.status(404).json({ error: { code: 'not_found', message: `No route for ${req.method} ${req.path}` } });
};

function errorHandler(logger: Logger): ErrorRequestHandler {
  return (err: unknown, _req, res, _next) => {
    if (err instanceof AppError) {
      res.status(err.status).json({ error: { code: err.code, message: err.message, details: err.details } });
      return;
    }
    if (err instanceof ZodError) {
      res.status(400).json({
        error: {
          code: 'validation_failed',
          message: 'Some fields are missing or invalid.',
          details: err.issues.map((i) => ({ path: i.path.join('.'), message: i.message })),
        },
      });
      return;
    }
    if (err instanceof multer.MulterError) {
      if (err.code === 'LIMIT_FILE_SIZE') {
        const mb = MAX_UPLOAD_BYTES / (1024 * 1024);
        res.status(413).json({ error: { code: 'file_too_large', message: `Files must be ${mb} MB or smaller.` } });
      } else {
        res.status(400).json({ error: { code: 'invalid_upload', message: 'The upload was not in the expected form.' } });
      }
      return;
    }
    if (err instanceof mongoose.Error.CastError) {
      res.status(400).json({ error: { code: 'invalid_value', message: `${err.path} is not valid.` } });
      return;
    }
    if (isBodyParseError(err)) {
      res.status(400).json({ error: { code: 'invalid_json', message: 'The request body is not valid JSON.' } });
      return;
    }
    logger.error({ err }, 'unhandled error');
    res.status(500).json({ error: { code: 'internal', message: 'Something went wrong on our side. Please try again.' } });
  };
}

function isBodyParseError(err: unknown): boolean {
  return typeof err === 'object' && err !== null && (err as { type?: unknown }).type === 'entity.parse.failed';
}
