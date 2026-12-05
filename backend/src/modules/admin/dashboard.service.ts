import type { Deps } from '../../deps.js';
import type { Role } from '../../models/common.js';
import { Booking } from '../../models/booking.js';
import { Conversation, SUPPORT_UNREAD_KEY } from '../../models/conversation.js';
import { Payment } from '../../models/payment.js';
import { Registration } from '../../models/registration.js';
import { Slot } from '../../models/slot.js';
import { User } from '../../models/user.js';
import { startOfLocalDay, weekStartDate } from '../gamification/periods.js';
import { cashoutSummary } from '../wallet/admin-money.service.js';
import { localDate } from '../wallet/money.js';

/** The admin home: what needs attention now, and today at a glance. Counts only, so it's cheap to poll. */
export async function getDashboard(deps: Deps) {
  const tz = deps.config.timezone;
  const now = deps.now();
  const today = localDate(now, tz);
  const todayStart = startOfLocalDay(today, tz);
  const weekStart = startOfLocalDay(weekStartDate(now, tz), tz);
  const strong = deps.config.business.rosterStrongMatchScore;
  const students = { roles: { $in: ['learner', 'tutor'] as Role[] } };

  const [
    pendingRegistrations,
    strongMatches,
    pendingTutorApplications,
    cashouts,
    awaitingTopups,
    liveSessions,
    unreadSupport,
    totalUsers,
    tutors,
    deactivated,
    newThisWeek,
    bookingsToday,
    completedToday,
    topupsToday,
    newUsersToday,
  ] = await Promise.all([
    Registration.countDocuments({ status: 'pending' }),
    Registration.countDocuments({ status: 'pending', bestScore: { $gte: strong } }),
    User.countDocuments({ 'tutorApplication.status': 'pending' }),
    cashoutSummary(deps),
    Payment.countDocuments({ status: 'awaiting_gcash', expiresAt: { $gt: now } }),
    Slot.countDocuments({ status: 'live' }),
    Conversation.countDocuments({ type: 'support', [`unread.${SUPPORT_UNREAD_KEY}`]: { $gt: 0 } }),
    User.countDocuments({ ...students, status: 'active' }),
    User.countDocuments({ roles: 'tutor', status: 'active' }),
    User.countDocuments({ ...students, status: 'deactivated' }),
    User.countDocuments({ ...students, createdAt: { $gte: weekStart } }),
    Booking.countDocuments({ createdAt: { $gte: todayStart } }),
    Slot.countDocuments({ status: 'completed', endedAt: { $gte: todayStart } }),
    Payment.aggregate<{ count: number; centavos: number }>([
      { $match: { status: 'honey_added', honeyAddedAt: { $gte: todayStart } } },
      { $group: { _id: null, count: { $sum: 1 }, centavos: { $sum: '$pesoCentavos' } } },
    ]),
    User.countDocuments({ ...students, createdAt: { $gte: todayStart } }),
  ]);

  return {
    generatedAt: now.toISOString(),
    // The red counts on the sidebar.
    attention: {
      pendingRegistrations,
      strongMatches,
      pendingTutorApplications,
      cashoutsDue: cashouts.due.count,
      cashoutsOverdue: cashouts.overdue.count,
      unreadSupport,
    },
    cashouts,
    topups: { awaiting: awaitingTopups },
    live: { sessions: liveSessions },
    // tutors: Forager Bees · learnersOnly: Apprentice Bees (every tutor can learn too).
    users: { active: totalUsers, tutors, learnersOnly: totalUsers - tutors, deactivated, newThisWeek },
    today: {
      date: today,
      newUsers: newUsersToday,
      bookings: bookingsToday,
      completedSessions: completedToday,
      topups: topupsToday[0]?.count ?? 0,
      topupPesos: (topupsToday[0]?.centavos ?? 0) / 100,
    },
  };
}
