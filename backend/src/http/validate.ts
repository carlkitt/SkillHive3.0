import type { Request } from 'express';
import { Types } from 'mongoose';
import { z } from 'zod';
import { notFound, unauthorized } from '../lib/errors.js';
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

const OBJECT_ID = /^[a-f0-9]{24}$/i;

/** An ID in a body or query: 400 if it isn't one. Gives an ObjectId (aggregations don't cast strings). */
export const objectIdSchema = z
  .string()
  .regex(OBJECT_ID, 'Not a valid ID.')
  .transform((v) => new Types.ObjectId(v));

/** An ID in the path: anything that isn't one simply doesn't exist (404). */
export function idParam(req: Request, name = 'id'): Types.ObjectId {
  const value = req.params[name];
  if (typeof value !== 'string' || !OBJECT_ID.test(value)) throw notFound();
  return new Types.ObjectId(value);
}

/** ?page=1&limit=20, with a ceiling so one request can't ask for everything. */
export const pageSchema = z.object({
  page: z.coerce.number().int().min(1).max(1000).default(1),
  limit: z.coerce.number().int().min(1).max(50).default(20),
});
export type PageQuery = z.infer<typeof pageSchema>;

export interface Page<T> {
  items: T[];
  page: number;
  hasMore: boolean;
}

/** Turns `limit + 1` fetched rows into a page (the extra row only says whether there are more). */
export function toPage<T>(rows: T[], { page, limit }: PageQuery): Page<T> {
  return { items: rows.slice(0, limit), page, hasMore: rows.length > limit };
}
