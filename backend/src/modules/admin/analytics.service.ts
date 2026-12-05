import type { PipelineStage, Types } from 'mongoose';
import type { Deps } from '../../deps.js';
import { Booking } from '../../models/booking.js';
import { Cashout } from '../../models/cashout.js';
import { HoneyTransaction } from '../../models/honey-transaction.js';
import { Payment } from '../../models/payment.js';
import { Slot } from '../../models/slot.js';
import { User } from '../../models/user.js';
import { datesOf, resolveRange, type DateRange, type DateRangeQuery } from './range.js';

/**
 * The Analytics page: day-by-day series and top lists for a date range (Asia/Manila days).
 * Money comes from the ledger and payment records, so it agrees with the reports.
 */

export interface DayPoint {
  date: string;
  newUsers: number;
  bookings: number;
  completedSessions: number;
  topupPesos: number;
  honeyIssued: number;
  cashoutPesos: number;
}

export interface AnalyticsTotals {
  newUsers: number;
  bookings: number;
  /** Honey learners paid for bookings in the range (after vouchers). */
  bookingHoney: number;
  completedSessions: number;
  topups: number;
  topupPesos: number;
  /** Honey added to wallets by those top-ups. */
  honeyIssued: number;
  cashoutsPaid: number;
  cashoutPesos: number;
  /** Honey SkillHive paid for vouchers on sessions completed in the range. */
  voucherHoney: number;
  /** Honey tutors earned from sessions completed in the range. */
  tutorEarnings: number;
}

interface DayCount {
  _id: string;
  n: number;
  sum?: number;
}

function byDay(field: string, tz: string, sumField?: string): PipelineStage[] {
  return [
    {
      $group: {
        _id: { $dateToString: { format: '%Y-%m-%d', date: `$${field}`, timezone: tz } },
        n: { $sum: 1 },
        ...(sumField ? { sum: { $sum: `$${sumField}` } } : {}),
      },
    },
  ];
}

const inRange = (field: string, range: DateRange) => ({ [field]: { $gte: range.start, $lt: range.end } });

export async function getAnalytics(deps: Deps, query: DateRangeQuery) {
  const range = resolveRange(deps, query);
  const tz = deps.config.timezone;

  const [users, bookings, completed, topups, cashouts, earnings, topTutors, topCategories, topSessions] = await Promise.all([
    User.aggregate<DayCount>([{ $match: { roles: { $in: ['learner', 'tutor'] }, ...inRange('createdAt', range) } }, ...byDay('createdAt', tz)]),
    Booking.aggregate<DayCount>([{ $match: inRange('createdAt', range) }, ...byDay('createdAt', tz, 'paidHoney')]),
    Slot.aggregate<DayCount>([{ $match: { status: 'completed', ...inRange('endedAt', range) } }, ...byDay('endedAt', tz)]),
    Payment.aggregate<DayCount & { honey: number }>([
      { $match: { status: 'honey_added', ...inRange('honeyAddedAt', range) } },
      {
        $group: {
          _id: { $dateToString: { format: '%Y-%m-%d', date: '$honeyAddedAt', timezone: tz } },
          n: { $sum: 1 },
          sum: { $sum: '$pesoCentavos' },
          honey: { $sum: '$honey' },
        },
      },
    ]),
    Cashout.aggregate<DayCount>([{ $match: { status: 'paid', ...inRange('paidAt', range) } }, ...byDay('paidAt', tz, 'pesoCentavos')]),
    Booking.aggregate<{ earned: number; vouchers: number }>([
      { $match: { status: 'completed', ...inRange('completedAt', range) } },
      { $group: { _id: null, earned: { $sum: '$priceHoney' }, vouchers: { $sum: '$discountHoney' } } },
    ]),
    Booking.aggregate<{ _id: Types.ObjectId; sessions: number; learners: number; honey: number; tutor: { username: string; fullName: string } }>([
      { $match: { status: 'completed', ...inRange('completedAt', range) } },
      { $group: { _id: '$tutor', slots: { $addToSet: '$slot' }, learners: { $addToSet: '$learner' }, honey: { $sum: '$priceHoney' } } },
      { $project: { sessions: { $size: '$slots' }, learners: { $size: '$learners' }, honey: 1 } },
      { $sort: { honey: -1, sessions: -1 } },
      { $limit: 10 },
      { $lookup: { from: 'users', localField: '_id', foreignField: '_id', as: 'tutor', pipeline: [{ $project: { username: 1, fullName: 1 } }] } },
      { $unwind: { path: '$tutor', preserveNullAndEmptyArrays: true } },
    ]),
    Booking.aggregate<{ _id: Types.ObjectId; bookings: number; honey: number; category: { name: string } }>([
      { $match: inRange('createdAt', range) },
      { $lookup: { from: 'sessions', localField: 'session', foreignField: '_id', as: 's', pipeline: [{ $project: { category: 1 } }] } },
      { $unwind: '$s' },
      { $group: { _id: '$s.category', bookings: { $sum: 1 }, honey: { $sum: '$paidHoney' } } },
      { $sort: { bookings: -1 } },
      { $limit: 10 },
      { $lookup: { from: 'categories', localField: '_id', foreignField: '_id', as: 'category', pipeline: [{ $project: { name: 1 } }] } },
      { $unwind: { path: '$category', preserveNullAndEmptyArrays: true } },
    ]),
    Booking.aggregate<{ _id: Types.ObjectId; bookings: number; session: { title: string } }>([
      { $match: inRange('createdAt', range) },
      { $group: { _id: '$session', bookings: { $sum: 1 } } },
      { $sort: { bookings: -1 } },
      { $limit: 10 },
      { $lookup: { from: 'sessions', localField: '_id', foreignField: '_id', as: 'session', pipeline: [{ $project: { title: 1 } }] } },
      { $unwind: { path: '$session', preserveNullAndEmptyArrays: true } },
    ]),
  ]);

  const index = <T extends { _id: string }>(rows: T[]) => new Map(rows.map((r) => [r._id, r]));
  const [u, b, c, t, o] = [index(users), index(bookings), index(completed), index(topups), index(cashouts)];
  const daily: DayPoint[] = datesOf(range).map((date) => ({
    date,
    newUsers: u.get(date)?.n ?? 0,
    bookings: b.get(date)?.n ?? 0,
    completedSessions: c.get(date)?.n ?? 0,
    topupPesos: (t.get(date)?.sum ?? 0) / 100,
    honeyIssued: t.get(date)?.honey ?? 0,
    cashoutPesos: (o.get(date)?.sum ?? 0) / 100,
  }));
  const total = <T>(rows: T[], pick: (r: T) => number) => rows.reduce((s, r) => s + pick(r), 0);
  const totals: AnalyticsTotals = {
    newUsers: total(users, (r) => r.n),
    bookings: total(bookings, (r) => r.n),
    bookingHoney: total(bookings, (r) => r.sum ?? 0),
    completedSessions: total(completed, (r) => r.n),
    topups: total(topups, (r) => r.n),
    topupPesos: total(topups, (r) => r.sum ?? 0) / 100,
    honeyIssued: total(topups, (r) => r.honey),
    cashoutsPaid: total(cashouts, (r) => r.n),
    cashoutPesos: total(cashouts, (r) => r.sum ?? 0) / 100,
    voucherHoney: earnings[0]?.vouchers ?? 0,
    tutorEarnings: earnings[0]?.earned ?? 0,
  };

  return {
    range: { from: range.from, to: range.to, days: range.days },
    totals,
    daily,
    topTutors: topTutors.map((r) => ({
      tutorId: String(r._id),
      username: r.tutor?.username ?? '',
      fullName: r.tutor?.fullName ?? 'Deleted account',
      sessions: r.sessions,
      learners: r.learners,
      honeyEarned: r.honey,
    })),
    topCategories: topCategories.map((r) => ({
      categoryId: String(r._id),
      name: r.category?.name ?? 'Removed category',
      bookings: r.bookings,
      honey: r.honey,
    })),
    topSessions: topSessions.map((r) => ({ sessionId: String(r._id), title: r.session?.title ?? 'Removed session', bookings: r.bookings })),
  };
}

/** Honey in wallets right now, by kind (for the summary report). */
export async function honeyInCirculation(): Promise<{ balance: number; cashable: number; held: number }> {
  const [row] = await HoneyTransaction.aggregate<{ balance: number; cashable: number; held: number }>([
    { $group: { _id: null, balance: { $sum: '$amount' }, cashable: { $sum: '$cashableDelta' }, held: { $sum: '$heldDelta' } } },
  ]);
  return { balance: row?.balance ?? 0, cashable: row?.cashable ?? 0, held: row?.held ?? 0 };
}
