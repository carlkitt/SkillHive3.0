import { localDate, localParts } from '../wallet/money.js';
import type { MissionPeriod } from '../../models/mission.js';

/**
 * Calendar periods on the business clock (Asia/Manila): days for daily missions, weeks from
 * Monday for weekly ones, months for the "Hive" leaderboard.
 */

const pad = (n: number) => String(n).padStart(2, '0');

/** "YYYY-MM-DD" moved by `days` (calendar arithmetic only). */
export function shiftDate(date: string, days: number): string {
  const [y, m, d] = date.split('-').map(Number) as [number, number, number];
  const t = new Date(Date.UTC(y, m - 1, d + days));
  return `${t.getUTCFullYear()}-${pad(t.getUTCMonth() + 1)}-${pad(t.getUTCDate())}`;
}

/** The instant a local date starts (00:00 on the wall clock of `timeZone`). */
export function startOfLocalDay(date: string, timeZone: string): Date {
  const [y, m, d] = date.split('-').map(Number) as [number, number, number];
  const midnightUtc = Date.UTC(y, m - 1, d);
  let result = midnightUtc;
  // Twice, so a day on which the offset changes still lands on its own midnight.
  for (let i = 0; i < 2; i++) {
    const p = localParts(new Date(result), timeZone);
    const [hh, mm] = p.time.split(':').map(Number) as [number, number];
    const offset = Date.UTC(p.year, p.month - 1, p.day, hh, mm) - result;
    result = midnightUtc - offset;
  }
  return new Date(result);
}

/** The Monday of the week `at` falls in, as "YYYY-MM-DD". */
export function weekStartDate(at: Date, timeZone: string): string {
  const p = localParts(at, timeZone);
  return shiftDate(localDate(at, timeZone), -((p.weekday + 6) % 7));
}

/** "D2026-12-04" or "W2026-11-30": which count a mission event adds to. */
export function periodKey(period: MissionPeriod, at: Date, timeZone: string): string {
  return period === 'daily' ? `D${localDate(at, timeZone)}` : `W${weekStartDate(at, timeZone)}`;
}

/** When the current period ends: next midnight, or next Monday 00:00. */
export function periodEnd(period: MissionPeriod, at: Date, timeZone: string): Date {
  const next = period === 'daily' ? shiftDate(localDate(at, timeZone), 1) : shiftDate(weekStartDate(at, timeZone), 7);
  return startOfLocalDay(next, timeZone);
}

/** The month `at` falls in: [start, end). */
export function monthRange(at: Date, timeZone: string): { from: Date; to: Date } {
  const p = localParts(at, timeZone);
  const first = `${p.year}-${pad(p.month)}-01`;
  const nextFirst = p.month === 12 ? `${p.year + 1}-01-01` : `${p.year}-${pad(p.month + 1)}-01`;
  return { from: startOfLocalDay(first, timeZone), to: startOfLocalDay(nextFirst, timeZone) };
}
