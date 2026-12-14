import type { Types } from 'mongoose';
import type { Deps } from '../../deps.js';
import { withTransaction } from '../../db/connect.js';
import { duplicateKeyField } from '../../db/errors.js';
import { conflict, notFound } from '../../lib/errors.js';
import { Mission, type MissionDoc, type MissionEvent, type MissionPeriod } from '../../models/mission.js';
import { MissionProgress, type MissionProgressDoc } from '../../models/mission-progress.js';
import { User } from '../../models/user.js';
import { notify } from '../notifications/notifications.service.js';
import { localDate } from '../wallet/money.js';
import { levelProgress, type LevelProgress } from './levels.js';
import { periodEnd, periodKey, shiftDate, weekStartDate } from './periods.js';
import { addXp, announceLevelUps, changePoints, type LevelUp } from './points.service.js';

/**
 * Daily and weekly missions (proposal p. 16): the server counts real actions, so a mission
 * can't be completed from the app, and each reward is claimed once.
 */

interface DefaultMission {
  key: string;
  title: string;
  period: MissionPeriod;
  event: MissionEvent;
  target: number;
  rewardPoints: number;
  rewardXp: number;
  audience?: 'all' | 'tutor';
}

/** The starting set (from v1's mission list and the proposal). Admins edit them in Phase 7. */
export const DEFAULT_MISSIONS: DefaultMission[] = [
  { key: 'daily-login', title: 'Log in today', period: 'daily', event: 'login', target: 1, rewardPoints: 10, rewardXp: 5 },
  { key: 'daily-book', title: 'Book a session', period: 'daily', event: 'booking_made', target: 1, rewardPoints: 25, rewardXp: 15 },
  { key: 'daily-message', title: 'Send a message', period: 'daily', event: 'message_sent', target: 1, rewardPoints: 15, rewardXp: 5 },
  { key: 'daily-leaderboard', title: 'Check the leaderboard', period: 'daily', event: 'leaderboard_viewed', target: 1, rewardPoints: 10, rewardXp: 5 },
  { key: 'weekly-book-3', title: 'Book 3 sessions', period: 'weekly', event: 'booking_made', target: 3, rewardPoints: 50, rewardXp: 40 },
  { key: 'weekly-attend-2', title: 'Attend 2 sessions', period: 'weekly', event: 'session_attended', target: 2, rewardPoints: 60, rewardXp: 50 },
  {
    key: 'weekly-teach-2',
    title: 'Teach 2 sessions',
    period: 'weekly',
    event: 'session_taught',
    target: 2,
    rewardPoints: 60,
    rewardXp: 60,
    audience: 'tutor',
  },
  { key: 'weekly-review', title: 'Give feedback', period: 'weekly', event: 'review_posted', target: 1, rewardPoints: 20, rewardXp: 15 },
  { key: 'weekly-refer', title: 'Refer a friend', period: 'weekly', event: 'friend_referred', target: 1, rewardPoints: 30, rewardXp: 20 },
];

/** Adds missing default missions; never changes one that exists (an admin may have edited it). */
export async function ensureDefaultMissions(): Promise<void> {
  await Mission.bulkWrite(
    DEFAULT_MISSIONS.map((m, i) => ({
      updateOne: {
        filter: { key: m.key },
        update: { $setOnInsert: { audience: 'all', ...m, sortOrder: i + 1, active: true } },
        upsert: true,
      },
    })),
  );
}

const forUser = (m: Pick<MissionDoc, 'audience'>, roles: readonly string[]) => m.audience !== 'tutor' || roles.includes('tutor');

/** Adds one count to `progress`'s period; the unique index makes simultaneous first counts safe. */
async function bump(userId: string | Types.ObjectId, missionId: Types.ObjectId, key: string, times: number) {
  const update = () =>
    MissionProgress.findOneAndUpdate(
      { user: userId, mission: missionId, periodKey: key },
      { $inc: { count: times } },
      { upsert: true, returnDocument: 'after' },
    ).lean();
  try {
    return await update();
  } catch (err) {
    if (duplicateKeyField(err) === null) throw err;
    return update(); // another request created it a moment earlier
  }
}

/**
 * Records that the user did `event` (`times` times). Called after the action's transaction has
 * committed. Never throws: a mission that couldn't be counted is logged, the action stands.
 */
export async function track(deps: Deps, userId: string | Types.ObjectId, event: MissionEvent, times = 1): Promise<void> {
  if (times < 1) return;
  try {
    const missions = await Mission.find({ active: true, event }).lean();
    if (missions.length === 0) return;
    const user = await User.findById(userId).select({ roles: 1, status: 1 }).lean();
    if (!user || user.status !== 'active') return;
    const now = deps.now();

    for (const mission of missions) {
      if (!forUser(mission, user.roles)) continue;
      const progress = await bump(userId, mission._id, periodKey(mission.period, now, deps.config.timezone), times);
      if (!progress || progress.count < mission.target || progress.completedAt) continue;
      const done = await MissionProgress.updateOne({ _id: progress._id, completedAt: null }, { $set: { completedAt: now } });
      if (done.modifiedCount === 0) continue;
      await notify(deps, userId, {
        type: 'mission.completed',
        title: `Mission complete: ${mission.title}`,
        body: mission.rewardPoints > 0 ? `+${mission.rewardPoints} points waiting for you.` : 'Claim your reward.',
        data: { missionId: String(mission._id) },
      });
    }
  } catch (err) {
    deps.logger.warn({ err, event }, 'mission event not counted');
  }
}

export interface MissionView {
  id: string;
  key: string;
  title: string;
  period: MissionPeriod;
  /** What counts toward it (the app picks the mission's icon from it). */
  event: MissionEvent;
  target: number;
  /** Never above the target. */
  count: number;
  rewardPoints: number;
  rewardXp: number;
  completed: boolean;
  claimed: boolean;
  resetsAt: string;
}

function toMissionView(m: MissionDoc, p: MissionProgressDoc | undefined, resetsAt: Date): MissionView {
  return {
    id: String(m._id),
    key: m.key,
    title: m.title,
    period: m.period,
    event: m.event,
    target: m.target,
    count: Math.min(p?.count ?? 0, m.target),
    rewardPoints: m.rewardPoints,
    rewardXp: m.rewardXp,
    completed: Boolean(p?.completedAt),
    claimed: Boolean(p?.claimedAt),
    resetsAt: resetsAt.toISOString(),
  };
}

export interface StreakView {
  /** Days in a row the user opened the app, up to today (or yesterday, until today counts). */
  days: number;
  /** Today counts already. */
  today: boolean;
  /** This week, Monday to Sunday: the days the user opened the app. */
  week: boolean[];
}

export interface MissionsOverview {
  progress: LevelProgress & { points: number };
  /** Rewards waiting: the number on the Missions button. */
  claimable: number;
  missions: MissionView[];
  /** Null while no daily login mission is switched on for the user: it is what counts the days. */
  streak: StreakView | null;
}

/** How far back a streak is counted. */
const STREAK_LOOKBACK_DAYS = 366;

/**
 * The day streak on Home, read from the daily login missions' counts: a day with a count is a
 * day the user signed in or the app renewed its session (auth.service tracks both as `login`).
 */
async function loginStreak(
  deps: Deps,
  userId: string,
  loginMissions: readonly Pick<MissionDoc, '_id'>[],
  now: Date,
): Promise<StreakView | null> {
  if (loginMissions.length === 0) return null;
  const tz = deps.config.timezone;
  const today = localDate(now, tz);
  const rows = await MissionProgress.find({
    user: userId,
    mission: { $in: loginMissions.map((m) => m._id) },
    periodKey: { $gte: `D${shiftDate(today, -STREAK_LOOKBACK_DAYS)}`, $lte: `D${today}` },
    count: { $gt: 0 },
  })
    .select({ periodKey: 1 })
    .lean();
  const seen = new Set(rows.map((r) => r.periodKey.slice(1)));
  const todayCounts = seen.has(today);
  let days = 0;
  for (let day = todayCounts ? today : shiftDate(today, -1); seen.has(day); day = shiftDate(day, -1)) days += 1;
  const monday = weekStartDate(now, tz);
  return { days, today: todayCounts, week: Array.from({ length: 7 }, (_, i) => seen.has(shiftDate(monday, i))) };
}

/** Today's and this week's missions with the user's progress, plus level progress and points. */
export async function listMissions(deps: Deps, userId: string): Promise<MissionsOverview> {
  const user = await User.findById(userId).select({ roles: 1, points: 1, xp: 1, level: 1 }).lean();
  if (!user) throw notFound('User not found.');
  const now = deps.now();
  const tz = deps.config.timezone;
  const missions = (await Mission.find({ active: true }).sort({ period: 1, sortOrder: 1, _id: 1 }).lean()).filter((m) =>
    forUser(m, user.roles),
  );
  const keys = { daily: periodKey('daily', now, tz), weekly: periodKey('weekly', now, tz) };
  const progress = await MissionProgress.find({
    user: userId,
    mission: { $in: missions.map((m) => m._id) },
    periodKey: { $in: [keys.daily, keys.weekly] },
  }).lean();
  const byMission = new Map(progress.map((p) => [`${String(p.mission)}:${p.periodKey}`, p]));
  const resets = { daily: periodEnd('daily', now, tz), weekly: periodEnd('weekly', now, tz) };

  const views = missions.map((m) => toMissionView(m, byMission.get(`${String(m._id)}:${keys[m.period]}`), resets[m.period]));
  const loginMissions = missions.filter((m) => m.event === 'login' && m.period === 'daily');
  return {
    progress: { ...levelProgress(user.xp, user.level, deps.config.business.levelXp), points: user.points },
    claimable: views.filter((v) => v.completed && !v.claimed).length,
    missions: views,
    streak: await loginStreak(deps, userId, loginMissions, now),
  };
}

/**
 * Pays a completed mission's reward, once: claimedAt moves from null to now in the same
 * transaction that adds the points and XP. A second claim (or a simultaneous one) finds it
 * already claimed.
 */
export async function claimMission(
  deps: Deps,
  userId: string,
  missionId: Types.ObjectId,
): Promise<{ mission: MissionView; points: number; xp: number; level: number; levelUp: LevelUp | null }> {
  const now = deps.now();
  const tz = deps.config.timezone;
  const mission = await Mission.findOne({ _id: missionId, active: true }).lean();
  const user = await User.findById(userId).select({ roles: 1 }).lean();
  if (!mission || !user || !forUser(mission, user.roles)) throw notFound('Mission not found.');
  const key = periodKey(mission.period, now, tz);

  const result = await withTransaction(async (session) => {
    const progress = await MissionProgress.findOneAndUpdate(
      { user: userId, mission: mission._id, periodKey: key, completedAt: { $ne: null }, claimedAt: null },
      { $set: { claimedAt: now } },
      { session, returnDocument: 'after' },
    ).lean();
    if (!progress) {
      const existing = await MissionProgress.findOne({ user: userId, mission: mission._id, periodKey: key }).session(session).lean();
      if (existing?.claimedAt) throw conflict('mission_already_claimed', 'You already claimed this reward.');
      const count = Math.min(existing?.count ?? 0, mission.target);
      throw conflict('mission_not_complete', `Finish the mission first (${count}/${mission.target}).`, { count, target: mission.target });
    }
    const points =
      mission.rewardPoints > 0
        ? await changePoints(session, {
            userId,
            delta: mission.rewardPoints,
            reason: 'mission',
            key: `mission:${String(progress._id)}`,
            ref: { kind: 'mission', id: mission._id },
            note: mission.title,
          })
        : null;
    const xp = await addXp(deps, session, userId, mission.rewardXp);
    return { progress, points, xp };
  });

  await announceLevelUps(deps, [result.xp.levelUp]);
  const points = result.points?.points ?? (await User.findById(userId).select({ points: 1 }).lean())?.points ?? 0;
  deps.realtime.toUser(userId, 'points:updated', { points });
  return {
    mission: toMissionView(mission, result.progress, periodEnd(mission.period, now, tz)),
    points,
    xp: result.xp.xp,
    level: result.xp.level,
    levelUp: result.xp.levelUp,
  };
}
