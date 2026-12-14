import { Types } from 'mongoose';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { badRequest } from '../../lib/errors.js';
import { escapeRegex } from '../../lib/text.js';
import { Booking } from '../../models/booking.js';
import { PointsEntry } from '../../models/points-entry.js';
import { Slot } from '../../models/slot.js';
import { User } from '../../models/user.js';
import { TUTOR_PUBLIC_FIELDS } from '../catalog/presenter.js';
import { toPublicUser, type PublicUser } from '../users/presenter.js';
import { localParts } from '../wallet/money.js';
import { track } from './missions.service.js';
import { monthRange } from './periods.js';

/**
 * Leaderboard (proposal p. 16): "Hive" ranks this month, "Hall of Fame" all time; Students
 * (Apprentice Bees) or Tutors (Forager Bees); optional college; by points, sessions or rating
 * (tutors). Your own rank is always in the answer, so the app can pin it at the bottom.
 */

export const leaderboardSchema = z.object({
  board: z.enum(['hive', 'hall']).default('hive'),
  role: z.enum(['learner', 'tutor']).default('learner'),
  // As the colleges list names it (up to 80 characters, like an account's college); any case.
  college: z.string().trim().min(1).max(80).optional(),
  sort: z.enum(['points', 'sessions', 'rating']).default('points'),
  limit: z.coerce.number().int().min(1).max(100).default(50),
});
type LeaderboardQuery = z.infer<typeof leaderboardSchema>;

export interface LeaderboardEntry {
  rank: number;
  user: PublicUser;
  /** Points, sessions or average rating, as sorted. */
  value: number;
}

export interface LeaderboardView {
  board: 'hive' | 'hall';
  role: 'learner' | 'tutor';
  sort: 'points' | 'sessions' | 'rating';
  college: string | null;
  /** The month being ranked (Hive only). */
  period: { from: string; to: string } | null;
  entries: LeaderboardEntry[];
  /** You, even when outside the top; rank is null if you have nothing to rank yet. */
  me: { rank: number | null; value: number; inBoard: boolean };
  colleges: string[];
}

type Scores = Map<string, number>;

/** Who can appear: active Students or Tutors, of one college if asked. */
function candidateFilter(q: Pick<LeaderboardQuery, 'role' | 'college'>) {
  return {
    status: 'active' as const,
    ...(q.role === 'tutor' ? { roles: 'tutor' as const } : { roles: { $eq: 'learner' as const, $ne: 'tutor' as const } }),
    ...(q.college ? { college: { $regex: `^${escapeRegex(q.college)}$`, $options: 'i' } } : {}),
  };
}

async function monthlyPoints(from: Date, to: Date): Promise<Scores> {
  const rows = await PointsEntry.aggregate<{ _id: Types.ObjectId; total: number }>([
    { $match: { createdAt: { $gte: from, $lt: to }, delta: { $gt: 0 } } },
    { $group: { _id: '$user', total: { $sum: '$delta' } } },
  ]);
  return new Map(rows.map((r) => [String(r._id), r.total]));
}

async function monthlySessions(role: 'learner' | 'tutor', from: Date, to: Date): Promise<Scores> {
  const rows =
    role === 'tutor'
      ? await Slot.aggregate<{ _id: Types.ObjectId; total: number }>([
          { $match: { status: 'completed', endedAt: { $gte: from, $lt: to } } },
          { $group: { _id: '$tutor', total: { $sum: 1 } } },
        ])
      : await Booking.aggregate<{ _id: Types.ObjectId; total: number }>([
          { $match: { status: 'completed', completedAt: { $gte: from, $lt: to } } },
          { $group: { _id: '$learner', total: { $sum: 1 } } },
        ]);
  return new Map(rows.map((r) => [String(r._id), r.total]));
}

/** Standard competition ranking: equal values share a rank (1, 2, 2, 4). */
function rank<T extends { value: number }>(rows: T[]): (T & { rank: number })[] {
  let lastValue = Number.NaN;
  let lastRank = 0;
  return rows.map((row, i) => {
    if (row.value !== lastValue) {
      lastRank = i + 1;
      lastValue = row.value;
    }
    return { ...row, rank: lastRank };
  });
}

export async function getLeaderboard(deps: Deps, viewerId: string, q: LeaderboardQuery): Promise<LeaderboardView> {
  if (q.sort === 'rating' && q.role !== 'tutor') throw badRequest('sort_not_available', 'Only tutors are ranked by rating.');
  const now = deps.now();
  const period = q.board === 'hive' ? monthRange(now, deps.config.timezone) : null;

  // Every candidate with their value. A university's users fit in memory comfortably.
  const candidates = await User.find(candidateFilter(q))
    .select({ _id: 1, pointsEarned: 1, sessionsAttended: 1, 'tutorProfile.sessionsDone': 1, 'tutorProfile.ratingAvg': 1, 'tutorProfile.ratingCount': 1 })
    .lean();
  let monthly: Scores | null = null;
  if (period && q.sort === 'points') monthly = await monthlyPoints(period.from, period.to);
  if (period && q.sort === 'sessions') monthly = await monthlySessions(q.role, period.from, period.to);

  const scored = candidates.map((u) => {
    const id = String(u._id);
    let value: number;
    let tiebreak = 0;
    if (q.sort === 'rating') {
      value = u.tutorProfile?.ratingCount ? Math.round((u.tutorProfile.ratingAvg ?? 0) * 100) / 100 : 0;
      tiebreak = u.tutorProfile?.ratingCount ?? 0;
    } else if (monthly) {
      value = monthly.get(id) ?? 0;
    } else if (q.sort === 'points') {
      value = u.pointsEarned ?? 0;
    } else {
      value = q.role === 'tutor' ? (u.tutorProfile?.sessionsDone ?? 0) : (u.sessionsAttended ?? 0);
    }
    return { id, value, tiebreak };
  });
  // Nobody is ranked for nothing: a board of zeros isn't a competition.
  const ranked = rank(scored.filter((s) => s.value > 0).sort((a, b) => b.value - a.value || b.tiebreak - a.tiebreak || a.id.localeCompare(b.id)));

  const top = ranked.slice(0, q.limit);
  const users = new Map(
    (await User.find({ _id: { $in: top.map((r) => new Types.ObjectId(r.id)) } }).select(TUTOR_PUBLIC_FIELDS).lean()).map((u) => [String(u._id), u]),
  );
  const mine = ranked.find((r) => r.id === viewerId);
  const colleges = (await User.distinct('college', { status: 'active', college: { $type: 'string', $ne: '' } })).sort();

  await track(deps, viewerId, 'leaderboard_viewed');
  return {
    board: q.board,
    role: q.role,
    sort: q.sort,
    college: q.college ?? null,
    period: period ? { from: period.from.toISOString(), to: period.to.toISOString() } : null,
    entries: top.flatMap((r) => {
      const u = users.get(r.id);
      return u ? [{ rank: r.rank, user: toPublicUser(u), value: r.value }] : [];
    }),
    me: { rank: mine?.rank ?? null, value: mine?.value ?? scored.find((s) => s.id === viewerId)?.value ?? 0, inBoard: candidates.some((c) => String(c._id) === viewerId) },
    colleges,
  };
}

// ---------------------------------------------------------------------------------------------
// Hall of Fame: the champions of past seasons

export const seasonsSchema = z.object({
  limit: z.coerce.number().int().min(1).max(24).default(12),
});
type SeasonsQuery = z.infer<typeof seasonsSchema>;

export interface SeasonChampion {
  user: PublicUser;
  /** Points earned (Students) or sessions taught (Tutors) in the month. */
  value: number;
}

export interface Season {
  /** "2026-11": the month on the business clock. */
  month: string;
  from: string;
  to: string;
  /** The Student who earned the most points in the month. */
  student: SeasonChampion | null;
  /** The Tutor who taught the most sessions in the month. */
  tutor: SeasonChampion | null;
}

type MonthTotals = { _id: { user: Types.ObjectId; month: string }; total: number }[];

/** Each month's highest total among `allowed`; equal totals go to whoever joined first. */
function championsByMonth(rows: MonthTotals, allowed: Set<string>): Map<string, { id: string; value: number }> {
  const best = new Map<string, { id: string; value: number }>();
  for (const row of rows) {
    const id = String(row._id.user);
    if (!allowed.has(id) || row.total <= 0) continue;
    const current = best.get(row._id.month);
    if (!current || row.total > current.value || (row.total === current.value && id < current.id)) best.set(row._id.month, { id, value: row.total });
  }
  return best;
}

/**
 * The Hall of Fame: for each of the last `limit` months before this one, the top Student (points
 * earned in it) and the top Tutor (sessions taught in it), newest first. Months in which nobody
 * scored are left out. Only active accounts are crowned, as on the boards.
 */
export async function getSeasons(deps: Deps, q: SeasonsQuery): Promise<{ seasons: Season[] }> {
  const timezone = deps.config.timezone;
  const months: { month: string; from: Date; to: Date }[] = [];
  let start = monthRange(deps.now(), timezone).from;
  for (let i = 0; i < q.limit; i++) {
    const range = monthRange(new Date(start.getTime() - 86_400_000), timezone);
    const p = localParts(range.from, timezone);
    months.push({ month: `${p.year}-${String(p.month).padStart(2, '0')}`, ...range });
    start = range.from;
  }
  const from = months[months.length - 1]!.from;
  const to = months[0]!.to;
  const monthOf = (field: string) => ({ $dateToString: { format: '%Y-%m', date: field, timezone } });

  const [students, tutors, points, sessions] = await Promise.all([
    User.distinct('_id', candidateFilter({ role: 'learner' })),
    User.distinct('_id', candidateFilter({ role: 'tutor' })),
    PointsEntry.aggregate<MonthTotals[number]>([
      { $match: { createdAt: { $gte: from, $lt: to }, delta: { $gt: 0 } } },
      { $group: { _id: { user: '$user', month: monthOf('$createdAt') }, total: { $sum: '$delta' } } },
    ]),
    Slot.aggregate<MonthTotals[number]>([
      { $match: { status: 'completed', endedAt: { $gte: from, $lt: to } } },
      { $group: { _id: { user: '$tutor', month: monthOf('$endedAt') }, total: { $sum: 1 } } },
    ]),
  ]);
  const topStudents = championsByMonth(points, new Set(students.map(String)));
  const topTutors = championsByMonth(sessions, new Set(tutors.map(String)));

  const ids = [...topStudents.values(), ...topTutors.values()].map((c) => new Types.ObjectId(c.id));
  const users = new Map((await User.find({ _id: { $in: ids } }).select(TUTOR_PUBLIC_FIELDS).lean()).map((u) => [String(u._id), u]));
  const champion = (c: { id: string; value: number } | undefined): SeasonChampion | null => {
    const u = c && users.get(c.id);
    return u ? { user: toPublicUser(u), value: c.value } : null;
  };

  return {
    seasons: months.flatMap(({ month, from: start, to: end }) => {
      const student = champion(topStudents.get(month));
      const tutor = champion(topTutors.get(month));
      return student || tutor ? [{ month, from: start.toISOString(), to: end.toISOString(), student, tutor }] : [];
    }),
  };
}
