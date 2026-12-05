import type { Config } from '../../config/env.js';
import { badRequest } from '../../lib/errors.js';

/**
 * The money arithmetic and calendar rules (BUILD_PLAN §7), kept free of I/O so they can be tested
 * on their own. Honey is always a whole number; pesos are integer centavos.
 */

type Business = Config['business'];

export interface TopupQuote {
  pesos: number;
  pesoCentavos: number;
  honey: number;
}

/** ₱20 → 19 Honey at ₱100 = 95. Only amounts on the ₱20 grid, within the limits, are accepted. */
export function quoteTopup(pesos: number, topup: Business['topup']): TopupQuote {
  const { minPesos, maxPesos, stepPesos, honeyPer100Pesos } = topup;
  if (!Number.isInteger(pesos) || pesos < minPesos || pesos > maxPesos || pesos % stepPesos !== 0) {
    throw badRequest(
      'invalid_topup_amount',
      `Top up ₱${minPesos} to ₱${maxPesos.toLocaleString('en-PH')}, in steps of ₱${stepPesos}.`,
      { minPesos, maxPesos, stepPesos },
    );
  }
  // Exact: the settings are checked at startup so every allowed amount converts to whole Honey.
  return { pesos, pesoCentavos: pesos * 100, honey: (pesos * honeyPer100Pesos) / 100 };
}

/** Pesos (in centavos) a cash-out of `honey` pays. */
export function cashoutCentavos(honey: number, cashout: Business['cashout']): number {
  return honey * cashout.centavosPerHoney;
}

interface LocalParts {
  year: number;
  month: number;
  day: number;
  /** 0 = Sunday … 6 = Saturday */
  weekday: number;
  /** "HH:mm", 24-hour */
  time: string;
}

const WEEKDAYS = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
const formatters = new Map<string, Intl.DateTimeFormat>();

/** The calendar date, weekday and time of `at` on the wall clock of `timeZone`. */
export function localParts(at: Date, timeZone: string): LocalParts {
  let fmt = formatters.get(timeZone);
  if (!fmt) {
    fmt = new Intl.DateTimeFormat('en-US', {
      timeZone,
      year: 'numeric',
      month: '2-digit',
      day: '2-digit',
      weekday: 'short',
      hour: '2-digit',
      minute: '2-digit',
      hourCycle: 'h23',
    });
    formatters.set(timeZone, fmt);
  }
  const parts = Object.fromEntries(fmt.formatToParts(at).map((p) => [p.type, p.value]));
  return {
    year: Number(parts['year']),
    month: Number(parts['month']),
    day: Number(parts['day']),
    weekday: WEEKDAYS.indexOf(parts['weekday']!),
    time: `${parts['hour']}:${parts['minute']}`,
  };
}

const pad = (n: number) => String(n).padStart(2, '0');

function addDays(p: Pick<LocalParts, 'year' | 'month' | 'day'>, days: number): string {
  // Calendar arithmetic only (no time zone involved), so UTC is safe here.
  const d = new Date(Date.UTC(p.year, p.month - 1, p.day + days));
  return `${d.getUTCFullYear()}-${pad(d.getUTCMonth() + 1)}-${pad(d.getUTCDate())}`;
}

/** "YYYY-MM-DD" of `at` in `timeZone`. */
export function localDate(at: Date, timeZone: string): string {
  return addDays(localParts(at, timeZone), 0);
}

/**
 * The moment the wall clock of `timeZone` shows `date` ("YYYY-MM-DD") at `time` ("HH:mm").
 * Found by guessing UTC and correcting by the zone's offset at the guess (twice, so a guess on
 * the other side of a daylight-saving change still lands; Manila has none).
 */
export function zonedDateTime(date: string, time: string, timeZone: string): Date {
  const [y, mo, d] = date.split('-').map(Number) as [number, number, number];
  const [h, mi] = time.split(':').map(Number) as [number, number];
  const wanted = Date.UTC(y, mo - 1, d, h, mi);
  let at = wanted;
  for (let i = 0; i < 2; i++) {
    const p = localParts(new Date(at), timeZone);
    const [ph, pm] = p.time.split(':').map(Number) as [number, number];
    const shown = Date.UTC(p.year, p.month - 1, p.day, ph, pm);
    at += wanted - shown;
  }
  return new Date(at);
}

/**
 * The Sunday a cash-out requested at `at` is paid (rule 8): Monday to Saturday → that week's
 * Sunday; a Saturday request after the cut-off, or any Sunday request → the Sunday after.
 */
export function payoutDateFor(at: Date, timeZone: string, saturdayCutoff: string): string {
  const p = localParts(at, timeZone);
  let days = p.weekday === 0 ? 7 : 7 - p.weekday;
  if (p.weekday === 6 && p.time > saturdayCutoff) days += 7;
  return addDays(p, days);
}
