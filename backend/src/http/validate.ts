import type { Request } from 'express';
import type { z } from 'zod';
import { unauthorized } from '../lib/errors.js';
import type { AuthContext } from '../types/express.js';

/** Parses input with a zod schema; a ZodError becomes a 400 `validation_failed` response. */
export function parse<T extends z.ZodType>(schema: T, data: unknown): z.infer<T> {
  return schema.parse(data);
}

/** The signed-in user on a private route. */
export function authOf(req: Request): AuthContext {
  if (!req.auth) throw unauthorized();
  return req.auth;
}

export function clientMeta(req: Request): { ip?: string; userAgent?: string } {
  const userAgent = req.get('user-agent')?.slice(0, 300);
  return { ...(req.ip ? { ip: req.ip } : {}), ...(userAgent ? { userAgent } : {}) };
}
