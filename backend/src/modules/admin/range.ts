import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { badRequest } from '../../lib/errors.js';
import { shiftDate, startOfLocalDay } from '../gamification/periods.js';
import { localDate } from '../wallet/money.js';

/** A calendar date on the business clock (Asia/Manila), e.g. "2026-12-05". */
export const localDateSchema = z
  .string()
  .regex(/^\d{4}-\d{2}-\d{2}$/, 'Use a date like 2026-12-05.')
  .refine((v) => !Number.isNaN(Date.parse(`${v}T00:00:00Z`)) && new Date(`${v}T00:00:00Z`).toISOString().startsWith(v), 'Not a real date.');

/** ?from=2026-11-01&to=2026-11-30: both days included. */
export const dateRangeSchema = z.object({
  from: localDateSchema.optional(),
  to: localDateSchema.optional(),
});
export type DateRangeQuery = z.infer<typeof dateRangeSchema>;

export interface DateRange {
  from: string;
  to: string;
  /** First instant of `from`. */
  start: Date;
  /** First instant after `to` (exclusive). */
  end: Date;
  days: number;
}

const MAX_DAYS = 366;

/** Fills in a missing end (today) or start (`defaultDays` back) and checks the range. */
export function resolveRange(deps: Deps, query: DateRangeQuery, defaultDays = 30): DateRange {
  const tz = deps.config.timezone;
  const to = query.to ?? localDate(deps.now(), tz);
  const from = query.from ?? shiftDate(to, -(defaultDays - 1));
  if (from > to) throw badRequest('invalid_range', 'The start date is after the end date.');
  const start = startOfLocalDay(from, tz);
  const end = startOfLocalDay(shiftDate(to, 1), tz);
  const days = Math.round((Date.parse(`${to}T00:00:00Z`) - Date.parse(`${from}T00:00:00Z`)) / 86_400_000) + 1;
  if (days > MAX_DAYS) throw badRequest('range_too_long', `Pick at most ${MAX_DAYS} days.`);
  return { from, to, start, end, days };
}

/** Every date of the range, in order. */
export function datesOf(range: DateRange): string[] {
  return Array.from({ length: range.days }, (_, i) => shiftDate(range.from, i));
}
