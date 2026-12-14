import type { Request, RequestHandler } from 'express';
import { ipKeyGenerator, rateLimit } from 'express-rate-limit';
import type { Config } from '../config/env.js';

const FIFTEEN_MINUTES = 15 * 60 * 1000;

function tooMany(message: string): RequestHandler {
  return (_req, res) => {
    res.status(429).json({ error: { code: 'too_many_requests', message } });
  };
}

const ipKey = (req: Request) => ipKeyGenerator(req.ip ?? 'unknown');

export type RateLimits = ReturnType<typeof createRateLimits>;

export function createRateLimits(config: Config) {
  const common = { standardHeaders: 'draft-8' as const, legacyHeaders: false };
  return {
    /** Every /api/v1 request, per client IP. */
    api: rateLimit({
      ...common,
      windowMs: 60 * 1000,
      limit: config.rateLimits.apiPerMin,
      keyGenerator: ipKey,
      handler: tooMany('Too many requests. Please slow down and try again in a minute.'),
    }),
    /** Sign-up, status checks, refresh and logout, per client IP. */
    auth: rateLimit({
      ...common,
      windowMs: FIFTEEN_MINUTES,
      limit: config.rateLimits.authPer15Min,
      keyGenerator: ipKey,
      handler: tooMany('Too many attempts. Please wait a few minutes and try again.'),
    }),
    /**
     * Follows and reactions, per signed-in user (it runs after the auth guard), so one account
     * can't flood tutors with follow notifications or churn the counts.
     */
    social: rateLimit({
      ...common,
      windowMs: 60 * 1000,
      limit: config.rateLimits.socialPerMin,
      keyGenerator: (req) => req.auth?.userId ?? ipKey(req),
      handler: tooMany('That’s a lot of taps. Please wait a minute and try again.'),
    }),
    /** Login, per client IP and username, so one attacker can't lock out everyone. */
    login: rateLimit({
      ...common,
      windowMs: FIFTEEN_MINUTES,
      limit: config.rateLimits.loginPer15Min,
      keyGenerator: (req) => {
        const body: unknown = req.body;
        const username =
          typeof body === 'object' && body !== null && typeof (body as { username?: unknown }).username === 'string'
            ? (body as { username: string }).username.trim().toLowerCase().slice(0, 40)
            : '';
        return `${ipKey(req)}|${username}`;
      },
      handler: tooMany('Too many login attempts. Please wait 15 minutes and try again.'),
    }),
  };
}
