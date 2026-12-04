import cors from 'cors';
import express, { type ErrorRequestHandler, type RequestHandler } from 'express';
import helmet from 'helmet';
import { pinoHttp } from 'pino-http';
import { ZodError } from 'zod';
import type { Config } from './config/env.js';
import { AppError } from './lib/errors.js';
import type { Logger } from './lib/logger.js';
import { APP_VERSION } from './version.js';

export interface AppDeps {
  config: Config;
  logger: Logger;
}

/** Builds the public API app. Routes are mounted per module as the phases land. */
export function createApp({ config, logger }: AppDeps): express.Express {
  const app = express();

  app.disable('x-powered-by');
  // Requests arrive through Tailscale Funnel / Serve on this machine.
  app.set('trust proxy', 'loopback');
  app.use(helmet());
  // Phones and desktop apps aren't browsers, so CORS only opens for origins listed in CORS_ORIGINS.
  app.use(cors({ origin: config.server.corsOrigins.length > 0 ? config.server.corsOrigins : false }));
  app.use(pinoHttp({ logger, autoLogging: { ignore: (req) => req.url === '/health' } }));
  app.use(express.json({ limit: '1mb' }));

  app.get('/health', (_req, res) => {
    res.json({ status: 'ok', version: APP_VERSION, time: new Date().toISOString() });
  });

  app.use(notFoundHandler);
  app.use(errorHandler(logger));

  return app;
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
