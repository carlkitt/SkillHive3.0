import type { Deps } from '../deps.js';
import { autoCloseSlots, sendReminders } from '../modules/bookings/bookings.service.js';
import { localDate, localParts } from '../modules/wallet/money.js';
import { sendCashoutSummary } from '../modules/wallet/admin-money.service.js';
import { reconcileTopups } from '../modules/wallet/topups.service.js';
import { auditLedger } from '../modules/wallet/wallet.service.js';

/**
 * Background jobs (BUILD_PLAN §8 "Jobs"). One API instance runs them, so a plain timer is
 * enough: no queue, no locks. A job never overlaps itself; a failure is logged and the job
 * simply runs again at its next turn.
 */
export interface Job {
  name: string;
  /** Whether the job should run now, given when it last started (null: not since start-up). */
  due(now: Date, lastRun: Date | null, deps: Deps): boolean;
  run(deps: Deps): Promise<void>;
}

const MINUTE = 60_000;

/** Every `ms`. */
export const every = (ms: number) => (now: Date, lastRun: Date | null) => !lastRun || now.getTime() - lastRun.getTime() >= ms;

/** Once a day, at or after `time` ("HH:mm") on the business clock (Asia/Manila). */
export const dailyAt = (time: string) => (now: Date, lastRun: Date | null, deps: Deps) => {
  const tz = deps.config.timezone;
  if (localParts(now, tz).time < time) return false;
  return !lastRun || localDate(lastRun, tz) !== localDate(now, tz) || localParts(lastRun, tz).time < time;
};

export const JOBS: Job[] = [
  {
    name: 'topup-reconcile',
    due: every(MINUTE),
    async run(deps) {
      const result = await reconcileTopups(deps);
      if (result.checked || result.expired || result.errors) deps.logger.info(result, 'top-up reconcile');
    },
  },
  {
    name: 'slot-auto-close',
    due: every(5 * MINUTE),
    async run(deps) {
      const result = await autoCloseSlots(deps);
      if (result.cancelled || result.completed) deps.logger.info(result, 'slots closed automatically');
    },
  },
  {
    name: 'slot-reminders',
    due: every(MINUTE),
    async run(deps) {
      const sent = await sendReminders(deps);
      if (sent) deps.logger.info({ sent }, 'slot reminders sent');
    },
  },
  {
    name: 'cashout-summary',
    // Sundays at 07:00 Manila: payout day.
    due: (now, lastRun, deps) => localParts(now, deps.config.timezone).weekday === 0 && dailyAt('07:00')(now, lastRun, deps),
    async run(deps) {
      const summary = await sendCashoutSummary(deps);
      if (summary.sent) deps.logger.info({ due: summary.due, overdue: summary.overdue }, 'Sunday cash-out summary sent to admins');
    },
  },
  {
    name: 'ledger-audit',
    due: dailyAt('03:00'),
    async run(deps) {
      const { checkedUsers, drift } = await auditLedger();
      if (drift.length > 0) {
        deps.logger.error({ checkedUsers, driftCount: drift.length, drift: drift.slice(0, 20) }, 'Honey ledger drift: wallets differ from their ledger');
      } else {
        deps.logger.info({ checkedUsers }, 'Honey ledger audit: every wallet matches its ledger');
      }
    },
  },
];

/** Starts the jobs; returns a function that stops them. */
export function startJobs(deps: Deps, jobs: Job[] = JOBS, tickMs = 15_000): () => void {
  const running = new Set<string>();
  const lastRun = new Map<string, Date>();

  const tick = () => {
    const now = deps.now();
    for (const job of jobs) {
      if (running.has(job.name) || !job.due(now, lastRun.get(job.name) ?? null, deps)) continue;
      running.add(job.name);
      lastRun.set(job.name, now);
      job
        .run(deps)
        .catch((err: unknown) => deps.logger.error({ err, job: job.name }, 'job failed'))
        .finally(() => running.delete(job.name));
    }
  };

  const timer = setInterval(tick, tickMs);
  timer.unref();
  return () => clearInterval(timer);
}
