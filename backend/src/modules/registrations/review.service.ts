import { Types, type ClientSession } from 'mongoose';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { withTransaction } from '../../db/connect.js';
import { duplicateKeyField } from '../../db/errors.js';
import { AppError, conflict, notFound } from '../../lib/errors.js';
import { escapeRegex, normalizeStudentId } from '../../lib/text.js';
import { objectIdSchema, pageSchema, toPage, type Page } from '../../http/validate.js';
import { ApprovalBatch } from '../../models/approval-batch.js';
import { Conversation } from '../../models/conversation.js';
import { HoneyTransaction } from '../../models/honey-transaction.js';
import { MissionProgress } from '../../models/mission-progress.js';
import { Notification } from '../../models/notification.js';
import { PointsEntry } from '../../models/points-entry.js';
import { ReconciliationLog } from '../../models/reconciliation-log.js';
import { RefreshToken } from '../../models/refresh-token.js';
import { Registration, type RegistrationDoc } from '../../models/registration.js';
import { RosterStudent, type RosterStudentDoc } from '../../models/roster-student.js';
import { User } from '../../models/user.js';
import type { AdminContext } from '../admin/context.js';
import { recordAudit } from '../audit/audit.service.js';
import { changePoints } from '../gamification/points.service.js';
import { scoreRosterMatch } from './matching.js';
import { afterApproval, approveInSession, approveRegistration } from './registrations.service.js';

/**
 * The admin side of sign-ups (proposal page 5): the review queue with roster matches, linking
 * another roster entry by hand, bulk approval of strong matches, and undoing the last batch.
 * Single approve and reject live in registrations.service.ts.
 */

const BULK_MAX = 200;

export const registrationListSchema = pageSchema.extend({
  status: z.enum(['pending', 'approved', 'rejected', 'all']).default('pending'),
  /** Name, username or student ID. */
  q: z.string().trim().max(100).optional(),
  minScore: z.coerce.number().int().min(0).max(100).optional(),
  sort: z.enum(['newest', 'oldest', 'score']).default('newest'),
});

export const approveSchema = z.object({
  rosterId: objectIdSchema.optional(),
  note: z.string().trim().max(1000).optional(),
});
export const rejectSchema = z.object({ note: z.string().trim().min(1, 'Tell the student why.').max(1000) });
export const linkSchema = z.object({ rosterId: objectIdSchema });
export const bulkApproveSchema = z.object({
  /** The rows ticked in the queue; all pending strong matches when left out. */
  registrationIds: z.array(objectIdSchema).min(1).max(BULK_MAX).optional(),
});
export const batchListSchema = pageSchema;

interface RosterEntryView {
  id: string;
  studentId: string;
  fullName: string;
  course?: string;
  yearLevel?: number;
  college?: string;
  section?: string;
  active: boolean;
}

function toRosterEntryView(r: RosterStudentDoc): RosterEntryView {
  return {
    id: String(r._id),
    studentId: r.studentId,
    fullName: r.fullName,
    course: r.course ?? undefined,
    yearLevel: r.yearLevel ?? undefined,
    college: r.college ?? undefined,
    section: r.section ?? undefined,
    active: r.active,
  };
}

interface MatchView {
  rosterId: string;
  score: number;
  reasons: string[];
  /** Null when the roster entry was deleted since. */
  roster: RosterEntryView | null;
}

export interface RegistrationView {
  id: string;
  studentId: string;
  fullName: string;
  course?: string;
  yearLevel?: number;
  college?: string;
  email?: string;
  username: string;
  wantsToTutor: boolean;
  referralCode?: string;
  /** Opens on the admin listener only. */
  idPhotoUrl: string | null;
  bestScore: number;
  /** Eligible for bulk approval (≥ ROSTER_STRONG_MATCH_SCORE, which needs a student-ID match). */
  strongMatch: boolean;
  topMatch: MatchView | null;
  linkedRosterId?: string;
  status: string;
  review?: { by?: string; at?: string; note?: string };
  userId?: string;
  batchId?: string;
  createdAt: string;
}

export interface RegistrationDetail extends RegistrationView {
  matches: MatchView[];
  linkedRoster: RosterEntryView | null;
  /** Why approving would fail right now. */
  conflicts: { usernameTaken: boolean; studentIdRegistered: boolean };
  referrer: { id: string; username: string; fullName: string } | null;
}

type RegistrationRow = RegistrationDoc & { _id: Types.ObjectId; createdAt: Date };

async function rosterById(ids: (Types.ObjectId | null | undefined)[]): Promise<Map<string, RosterStudentDoc>> {
  const wanted = ids.filter((id): id is Types.ObjectId => Boolean(id));
  if (wanted.length === 0) return new Map();
  const rows = await RosterStudent.find({ _id: { $in: wanted } }).lean();
  return new Map(rows.map((r) => [String(r._id), r]));
}

function toMatchView(m: RegistrationRow['rosterMatches'][number], roster: Map<string, RosterStudentDoc>): MatchView {
  const entry = roster.get(String(m.roster));
  return { rosterId: String(m.roster), score: m.score, reasons: m.reasons, roster: entry ? toRosterEntryView(entry) : null };
}

function toRegistrationView(deps: Deps, r: RegistrationRow, roster: Map<string, RosterStudentDoc>): RegistrationView {
  const top = r.rosterMatches[0];
  return {
    id: String(r._id),
    studentId: r.studentId,
    fullName: r.fullName,
    course: r.course ?? undefined,
    yearLevel: r.yearLevel ?? undefined,
    college: r.college ?? undefined,
    email: r.email ?? undefined,
    username: r.username,
    wantsToTutor: Boolean(r.wantsToTutor),
    referralCode: r.referralCode ?? undefined,
    idPhotoUrl: r.idPhotoPath ? `/api/v1/files/${r.idPhotoPath}` : null,
    bestScore: r.bestScore,
    strongMatch: r.bestScore >= deps.config.business.rosterStrongMatchScore,
    topMatch: top ? toMatchView(top, roster) : null,
    linkedRosterId: r.linkedRoster ? String(r.linkedRoster) : undefined,
    status: r.status,
    review: r.review?.at
      ? { by: r.review.by ? String(r.review.by) : undefined, at: r.review.at.toISOString(), note: r.review.note ?? undefined }
      : undefined,
    userId: r.user ? String(r.user) : undefined,
    batchId: r.batch ? String(r.batch) : undefined,
    createdAt: r.createdAt.toISOString(),
  };
}

export async function listRegistrations(deps: Deps, query: z.infer<typeof registrationListSchema>): Promise<Page<RegistrationView>> {
  const filter: Record<string, unknown> = {};
  if (query.status !== 'all') filter['status'] = query.status;
  if (query.minScore !== undefined) filter['bestScore'] = { $gte: query.minScore };
  if (query.q) {
    const name = { $regex: escapeRegex(query.q), $options: 'i' };
    filter['$or'] = [{ fullName: name }, { username: name }, { studentId: normalizeStudentId(query.q) }];
  }
  const sort: Record<string, 1 | -1> =
    query.sort === 'score' ? { bestScore: -1, createdAt: 1 } : query.sort === 'oldest' ? { createdAt: 1 } : { createdAt: -1 };
  const rows = (await Registration.find(filter)
    .sort({ ...sort, _id: 1 })
    .skip((query.page - 1) * query.limit)
    .limit(query.limit + 1)
    .lean()) as RegistrationRow[];
  const roster = await rosterById(rows.map((r) => r.rosterMatches[0]?.roster));
  return toPage(
    rows.map((r) => toRegistrationView(deps, r, roster)),
    query,
  );
}

export async function getRegistration(deps: Deps, id: Types.ObjectId): Promise<RegistrationDetail> {
  const reg = (await Registration.findById(id).lean()) as RegistrationRow | null;
  if (!reg) throw notFound('Sign-up not found.');
  const roster = await rosterById([...reg.rosterMatches.map((m) => m.roster), reg.linkedRoster]);
  const [usernameTaken, studentIdRegistered, referrer] = await Promise.all([
    reg.status === 'pending' ? User.exists({ username: reg.username }) : null,
    reg.status === 'pending' ? User.exists({ studentId: reg.studentId }) : null,
    reg.referralCode
      ? User.findOne({ 'referral.code': reg.referralCode }).select({ username: 1, fullName: 1 }).lean()
      : null,
  ]);
  const linked = reg.linkedRoster ? roster.get(String(reg.linkedRoster)) : undefined;
  return {
    ...toRegistrationView(deps, reg, roster),
    matches: reg.rosterMatches.map((m) => toMatchView(m, roster)),
    linkedRoster: linked ? toRosterEntryView(linked) : null,
    conflicts: { usernameTaken: Boolean(usernameTaken), studentIdRegistered: Boolean(studentIdRegistered) },
    referrer: referrer ? { id: String(referrer._id), username: referrer.username, fullName: referrer.fullName } : null,
  };
}

/**
 * "Link other entry": the admin found the student's roster entry by hand (a typo in the ID, a
 * changed surname). It is scored like any match and used when the sign-up is approved.
 */
export async function linkRosterEntry(
  deps: Deps,
  id: Types.ObjectId,
  input: z.infer<typeof linkSchema>,
  ctx: AdminContext,
): Promise<RegistrationDetail> {
  await withTransaction(async (session) => {
    const reg = await Registration.findById(id).session(session);
    if (!reg) throw notFound('Sign-up not found.');
    if (reg.status !== 'pending') throw conflict('registration_not_pending', 'This sign-up was already reviewed.');
    const roster = await RosterStudent.findById(input.rosterId).session(session).lean();
    if (!roster) throw notFound('Roster entry not found.');

    const match = scoreRosterMatch(reg, roster);
    const others = reg.rosterMatches.filter((m) => !m.roster.equals(roster._id)).map((m) => ({ roster: m.roster, score: m.score, reasons: m.reasons }));
    const matches = [...others, match].sort((a, b) => b.score - a.score);
    reg.set({ linkedRoster: roster._id, rosterMatches: matches, bestScore: matches[0]!.score });
    await reg.save({ session });

    await ReconciliationLog.create(
      [{ registration: reg._id, roster: roster._id, admin: ctx.adminId, action: 'linked', score: match.score }],
      { session },
    );
    await recordAudit(
      {
        actor: ctx.adminId,
        actorRoles: ['admin'],
        action: 'registration.linked',
        target: { kind: 'registration', id: reg._id },
        details: { rosterId: String(roster._id), studentId: roster.studentId, score: match.score },
        ...ctx.meta,
      },
      session,
    );
  });
  return getRegistration(deps, id);
}

// ---------------------------------------------------------------------------------------------
// Bulk approval and undo

export type SkipReason = 'not_found' | 'not_pending' | 'not_strong' | 'username_taken' | 'student_id_registered';

export interface BulkApproveResult {
  batch: { id: string; approvedCount: number; createdAt: string } | null;
  approved: { registrationId: string; userId: string; username: string }[];
  skipped: { registrationId: string; username?: string; reason: SkipReason }[];
}

/**
 * Approves pending sign-ups whose best roster match is strong (≥ ROSTER_STRONG_MATCH_SCORE),
 * all in one transaction, and records them as one batch that can be undone. Sign-ups that
 * would clash with an existing account are skipped up front, so one bad row doesn't stop the rest.
 */
export async function bulkApprove(deps: Deps, input: z.infer<typeof bulkApproveSchema>, ctx: AdminContext): Promise<BulkApproveResult> {
  const strong = deps.config.business.rosterStrongMatchScore;
  const skipped: BulkApproveResult['skipped'] = [];
  const ids = input.registrationIds ? [...new Map(input.registrationIds.map((i) => [String(i), i])).values()] : undefined;

  let candidates: RegistrationRow[];
  if (ids) {
    const found = (await Registration.find({ _id: { $in: ids } }).lean()) as RegistrationRow[];
    const byId = new Map(found.map((r) => [String(r._id), r]));
    candidates = [];
    for (const id of ids) {
      const r = byId.get(String(id));
      if (!r) skipped.push({ registrationId: String(id), reason: 'not_found' });
      else if (r.status !== 'pending') skipped.push({ registrationId: String(id), username: r.username, reason: 'not_pending' });
      else if (r.bestScore < strong) skipped.push({ registrationId: String(id), username: r.username, reason: 'not_strong' });
      else candidates.push(r);
    }
  } else {
    candidates = (await Registration.find({ status: 'pending', bestScore: { $gte: strong } })
      .sort({ createdAt: 1, _id: 1 })
      .limit(BULK_MAX)
      .lean());
  }

  const clashes = candidates.length
    ? await User.find({
        $or: [{ username: { $in: candidates.map((c) => c.username) } }, { studentId: { $in: candidates.map((c) => c.studentId) } }],
      })
        .select({ username: 1, studentId: 1 })
        .lean()
    : [];
  const takenNames = new Set(clashes.map((u) => u.username));
  const takenIds = new Set(clashes.map((u) => u.studentId).filter(Boolean));
  const eligible = candidates.filter((c) => {
    const reason: SkipReason | null = takenNames.has(c.username) ? 'username_taken' : takenIds.has(c.studentId) ? 'student_id_registered' : null;
    if (reason) skipped.push({ registrationId: String(c._id), username: c.username, reason });
    return !reason;
  });
  if (eligible.length === 0) return { batch: null, approved: [], skipped };

  const batchId = new Types.ObjectId();
  const { approved, createdAt } = await withTransaction(async (session) => {
    const done: { registrationId: Types.ObjectId; username: string; userId: Types.ObjectId; referrerId?: Types.ObjectId }[] = [];
    for (const reg of eligible) {
      const top = reg.rosterMatches[0];
      const result = await approveInSession(deps, session, reg._id, {
        ...ctx,
        batchId,
        rosterId: reg.linkedRoster ? String(reg.linkedRoster) : top ? String(top.roster) : undefined,
      });
      done.push({ registrationId: reg._id, username: reg.username, ...result });
    }
    const [batch] = await ApprovalBatch.create(
      [{ _id: batchId, admin: ctx.adminId, registrations: done.map((d) => d.registrationId), usersCreated: done.map((d) => d.userId) }],
      { session },
    );
    await recordAudit(
      {
        actor: ctx.adminId,
        actorRoles: ['admin'],
        action: 'registration.bulk_approved',
        target: { kind: 'approvalBatch', id: batchId },
        details: { approved: done.length, skipped: skipped.length, minScore: strong },
        ...ctx.meta,
      },
      session,
    );
    return { approved: done, createdAt: batch!.createdAt };
  });

  await afterApproval(deps, approved);
  deps.realtime.toAdmins('registrations:changed', { batchId: String(batchId) });
  return {
    batch: { id: String(batchId), approvedCount: approved.length, createdAt: createdAt.toISOString() },
    approved: approved.map((a) => ({ registrationId: String(a.registrationId), userId: String(a.userId), username: a.username })),
    skipped,
  };
}

export interface BatchView {
  id: string;
  adminId: string;
  approvedCount: number;
  createdAt: string;
  undoneAt?: string;
  undoneBy?: string;
  /** The newest batch that isn't undone; it can be undone while its accounts are unused. */
  isLatest: boolean;
}

export async function listBatches(query: z.infer<typeof batchListSchema>): Promise<Page<BatchView>> {
  const [rows, latest] = await Promise.all([
    ApprovalBatch.find()
      .sort({ _id: -1 })
      .skip((query.page - 1) * query.limit)
      .limit(query.limit + 1)
      .lean(),
    ApprovalBatch.findOne({ undoneAt: null }).sort({ _id: -1 }).select({ _id: 1 }).lean(),
  ]);
  return toPage(
    rows.map((b) => ({
      id: String(b._id),
      adminId: String(b.admin),
      approvedCount: b.usersCreated.length,
      createdAt: b.createdAt.toISOString(),
      undoneAt: b.undoneAt?.toISOString(),
      undoneBy: b.undoneBy ? String(b.undoneBy) : undefined,
      isLatest: latest ? latest._id.equals(b._id) : false,
    })),
    query,
  );
}

/** The accounts of a batch that have been used: signed in, been messaged, moved Honey or points, or referred someone. */
async function usedAccounts(session: ClientSession, userIds: Types.ObjectId[]): Promise<{ id: string; username: string }[]> {
  const users = await User.find({ _id: { $in: userIds } }).select({ username: 1, lastLoginAt: 1, 'referral.code': 1 }).session(session).lean();
  const codes = users.map((u) => u.referral?.code).filter((c): c is string => Boolean(c));
  // One at a time: a transaction's session can't run operations in parallel.
  const tokens = await RefreshToken.distinct('user', { user: { $in: userIds } }).session(session);
  const honey = await HoneyTransaction.distinct('user', { user: { $in: userIds } }).session(session);
  const points = await PointsEntry.distinct('user', { user: { $in: userIds } }).session(session);
  const chats = await Conversation.distinct('participants', { participants: { $in: userIds } }).session(session);
  const referred = codes.length ? await Registration.distinct('referralCode', { referralCode: { $in: codes } }).session(session) : [];
  const used = new Set([...tokens, ...honey, ...points, ...chats].map(String));
  const referredCodes = new Set(referred.map(String));
  return users
    .filter((u) => u.lastLoginAt || used.has(String(u._id)) || (u.referral?.code && referredCodes.has(u.referral.code)))
    .map((u) => ({ id: String(u._id), username: u.username }));
}

/**
 * Undoes the newest batch: its accounts are deleted and the sign-ups go back to the queue.
 * Only while none of its accounts has been used (see usedAccounts); referral points paid for
 * them are taken back, and if a referrer has already spent them the undo is refused.
 */
export async function undoBatch(deps: Deps, batchId: Types.ObjectId, ctx: AdminContext): Promise<{ batch: BatchView; restored: number }> {
  const restored = await withTransaction(async (session) => {
    const batch = await ApprovalBatch.findById(batchId).session(session);
    if (!batch) throw notFound('Batch not found.');
    if (batch.undoneAt) throw conflict('batch_already_undone', 'This batch was already undone.');
    if (await ApprovalBatch.exists({ _id: { $gt: batch._id }, undoneAt: null }).session(session)) {
      throw conflict('batch_not_latest', 'Only the newest batch can be undone.');
    }
    const userIds = batch.usersCreated;
    const used = await usedAccounts(session, userIds);
    if (used.length > 0) {
      throw conflict('batch_in_use', `This batch can't be undone: ${used.length} of its accounts are already in use.`, { users: used });
    }

    // Referral points paid for these accounts (only when REFERRAL_REWARD_POINTS > 0).
    const paid = await PointsEntry.find({ idempotencyKey: { $in: userIds.map((id) => `referral:${String(id)}`) } })
      .session(session)
      .lean();
    for (const entry of paid) {
      const newUserId = entry.idempotencyKey.slice('referral:'.length);
      try {
        await changePoints(session, {
          userId: entry.user,
          delta: -entry.delta,
          reason: 'referral',
          key: `referral-undo:${newUserId}`,
          ref: { kind: 'user', id: new Types.ObjectId(newUserId) },
          note: 'Referral reversed: the sign-up approval was undone',
          takeBack: true,
        });
      } catch (err) {
        if (err instanceof AppError && err.code === 'not_enough_points') {
          throw conflict('referral_points_spent', "This batch can't be undone: a referrer has already spent the points it gave them.");
        }
        throw err;
      }
    }

    await User.deleteMany({ _id: { $in: userIds } }, { session });
    await Notification.deleteMany({ user: { $in: userIds } }, { session });
    await MissionProgress.deleteMany({ user: { $in: userIds } }, { session });
    let reverted;
    try {
      reverted = await Registration.updateMany(
        { _id: { $in: batch.registrations }, batch: batch._id, status: 'approved' },
        { $set: { status: 'pending' }, $unset: { review: 1, user: 1, batch: 1, linkedRoster: 1 } },
        { session },
      );
    } catch (err) {
      if (duplicateKeyField(err)) throw conflict('registration_resubmitted', 'One of these students has signed up again since; review that sign-up first.');
      throw err;
    }
    await ReconciliationLog.insertMany(
      batch.registrations.map((r) => ({ registration: r, admin: ctx.adminId, action: 'undone', note: `Batch ${String(batch._id)} undone` })),
      { session },
    );
    batch.undoneAt = deps.now();
    batch.undoneBy = new Types.ObjectId(ctx.adminId);
    await batch.save({ session });
    await recordAudit(
      {
        actor: ctx.adminId,
        actorRoles: ['admin'],
        action: 'registration.batch_undone',
        target: { kind: 'approvalBatch', id: batch._id },
        details: { accountsDeleted: userIds.length, registrationsRestored: reverted.modifiedCount, referralPointsTakenBack: paid.length },
        ...ctx.meta,
      },
      session,
    );
    return reverted.modifiedCount;
  });

  deps.realtime.toAdmins('registrations:changed', { batchId: String(batchId) });
  const batch = await ApprovalBatch.findById(batchId).lean();
  return {
    batch: {
      id: String(batch!._id),
      adminId: String(batch!.admin),
      approvedCount: batch!.usersCreated.length,
      createdAt: batch!.createdAt.toISOString(),
      undoneAt: batch!.undoneAt?.toISOString(),
      undoneBy: batch!.undoneBy ? String(batch!.undoneBy) : undefined,
      isLatest: false,
    },
    restored,
  };
}

/**
 * Approves one sign-up. Without a roster entry picked, a strong top match (or one linked by
 * hand earlier) becomes the link, as in bulk approval; a weak one is only logged.
 */
export async function approveOne(
  deps: Deps,
  id: Types.ObjectId,
  input: z.infer<typeof approveSchema>,
  ctx: AdminContext,
): Promise<{ userId: string; registration: RegistrationDetail }> {
  let rosterId = input.rosterId ? String(input.rosterId) : undefined;
  if (!rosterId) {
    const reg = await Registration.findById(id).select({ linkedRoster: 1, rosterMatches: 1 }).lean();
    const top = reg?.rosterMatches[0];
    if (reg && !reg.linkedRoster && top && top.score >= deps.config.business.rosterStrongMatchScore) rosterId = String(top.roster);
  }
  const { userId } = await approveRegistration(deps, String(id), { ...ctx, rosterId, note: input.note });
  deps.realtime.toAdmins('registrations:changed', { id: String(id) });
  return { userId: String(userId), registration: await getRegistration(deps, id) };
}
