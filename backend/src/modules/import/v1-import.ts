/**
 * SkillHive 1 → 2.0 importer (BUILD_PLAN Phase 8). Two steps:
 *
 *   planImport(dump, options)   → every 2.0 document, in memory, plus a report (the dry run)
 *   applyImport(deps, plan)     → checks the database is empty, hashes passwords, saves
 *                                 pictures, then writes everything in one transaction
 *
 * v1 had three IDs for a person (users.user_id, tutors.id and the student ID number used by
 * bookings); each person becomes one ObjectId. Rows that can't be used are skipped with a reason
 * and counted, never fatal: v1's data has known inconsistencies ("7 booked of 3", slots of
 * missing sessions, messages saved twice).
 */
import { randomBytes } from 'node:crypto';
import { existsSync } from 'node:fs';
import { readFile } from 'node:fs/promises';
import path from 'node:path';
import { Types } from 'mongoose';
import type { SeatTier } from '../../config/env.js';
import { withTransaction } from '../../db/connect.js';
import type { Deps } from '../../deps.js';
import { randomCode, randomToken } from '../../lib/crypto.js';
import { AppError } from '../../lib/errors.js';
import { nameTokens, normalizeStudentId, toSlug } from '../../lib/text.js';
import { Booking } from '../../models/booking.js';
import { Category } from '../../models/category.js';
import { Conversation } from '../../models/conversation.js';
import { FeaturedTutor } from '../../models/featured-tutor.js';
import { HoneyTransaction } from '../../models/honey-transaction.js';
import { InventoryItem } from '../../models/inventory-item.js';
import { Message } from '../../models/message.js';
import { PointsEntry } from '../../models/points-entry.js';
import { Registration } from '../../models/registration.js';
import { Review } from '../../models/review.js';
import { RosterStudent } from '../../models/roster-student.js';
import { ShopItem } from '../../models/shop-item.js';
import { Slot } from '../../models/slot.js';
import { TutoringSession } from '../../models/tutoring-session.js';
import { User } from '../../models/user.js';
import { recordAudit } from '../audit/audit.service.js';
import { backfillPosts } from '../social/feed.service.js';
import { hashPassword, usernameSchema } from '../auth/passwords.js';
import { previewOf } from '../chat/chat.service.js';
import { IMAGE_PRESETS, type ImagePreset } from '../files/storage.js';
import { levelFor } from '../gamification/levels.js';
import { shiftDate } from '../gamification/periods.js';
import { rankRosterMatches, type RosterEntry } from '../registrations/matching.js';
import { seatLimitFor } from '../tutor/rules.js';
import { buildSearchText } from '../tutor/sessions.service.js';
import { localDate, localParts, zonedDateTime } from '../wallet/money.js';
import type { SqlDump, SqlTable, SqlValue } from './sql-dump.js';

export interface ImportOptions {
  now: Date;
  timeZone: string;
  /** How many dated slots each weekly v1 time becomes (its next N weeks), 1–12. */
  weeks: number;
  /** Replace every imported password with an unusable one (admins then give one-time passwords). */
  resetPasswords: boolean;
  /** A SkillHive 1 checkout: v1 picture paths ("assets/images/...") are read relative to it. */
  assetsDir?: string | undefined;
  seatTiers: readonly SeatTier[];
  videoCallMaxPeople: number;
  levelXp: readonly number[];
}

export function importOptionsFrom(deps: Deps, input: { weeks?: number; resetPasswords?: boolean; assetsDir?: string | undefined }): ImportOptions {
  const b = deps.config.business;
  return {
    now: deps.now(),
    timeZone: deps.config.timezone,
    weeks: Math.min(12, Math.max(1, input.weeks ?? 1)),
    resetPasswords: input.resetPasswords ?? false,
    assetsDir: input.assetsDir,
    seatTiers: b.slotSeatsByLevel,
    videoCallMaxPeople: b.videoCallMaxPeople,
    levelXp: b.levelXp,
  };
}

export interface TableReport {
  table: string;
  rows: number;
  imported: number;
  /** Reason → rows. */
  skipped: Record<string, number>;
  note?: string;
}

export interface ImportReport {
  dryRun: boolean;
  conflictBlocks: number;
  tables: TableReport[];
  /** 2.0 collection → documents written (or that would be). */
  created: Record<string, number>;
  passwords: { bcryptKept: number; plainTextHashed: number; replaced: number };
  pictures: { found: number; missing: number; saved: number; unreadable: number };
  warnings: string[];
}

type Doc = Record<string, unknown> & { _id: Types.ObjectId };
type PlannedPassword = { kind: 'bcrypt'; hash: string } | { kind: 'plain'; plain: string } | { kind: 'none' };

interface Picture {
  file: string;
  preset: ImagePreset;
  target: Doc;
  field: 'avatarPath' | 'imagePath';
  label: string;
}

export interface ImportPlan {
  report: ImportReport;
  docs: {
    categories: Doc[];
    users: Doc[];
    roster: Doc[];
    registrations: Doc[];
    sessions: Doc[];
    slots: Doc[];
    featured: Doc[];
    shopItems: Doc[];
    inventory: Doc[];
    pointsLedger: Doc[];
    conversations: Doc[];
    messages: Doc[];
  };
  passwords: { doc: Doc; password: PlannedPassword }[];
  pictures: Picture[];
}

export class ImportError extends AppError {
  constructor(message: string, details?: Record<string, unknown>) {
    super(409, 'import_refused', message, details);
  }
}

/** What happens to the v1 tables 2.0 has no place for (shown in the report). */
const NOT_CARRIED: Record<string, string> = {
  bookings: 'v1 bookings were for past weeks of weekly slots and had no Honey behind them; 2.0 bookings hold Honey, so none are carried over',
  notifications: 'old alerts about v1 bookings and payments',
  feedback: 'a 2.0 review belongs to a completed booking and v1 reviews have none; the ratings they gave stay on the sessions and tutors',
  feedback_helpful: 'belongs to v1 reviews (not carried over)',
  ratings: 'ratings without a session or a learner; tutors keep their v1 rating',
  reconciliation_log: 'v1 sign-up review history',
  approval_shadow: 'v1 sign-up review history',
  reject_comments: 'v1 sign-up review history',
  admin_logs: 'v1 admin history',
  verification_requests: 'v1 ID checks (2.0 sign-ups carry the ID photo)',
  voucher_usage: 'belongs to v1 bookings (not carried over)',
  transactions: 'v1 had no Honey wallet',
  session_attendance: 'v1 attendance of weekly slots',
  files: 'v1 file links (Firebase)',
  rewards: 'replaced by the shop and missions',
  tutor_categories: "taken from each tutor's sessions instead",
};

/** v1 tables whose rows are folded into another 2.0 document. */
const MERGED_INTO: Record<string, string> = {
  tutors: 'merged into the tutor’s account (rating, sessions done)',
  tutor_profiles: 'merged into the tutor’s account (bio, skills)',
  gamification: 'merged into the account (points, XP, level)',
  conversation_participants: 'the people in each chat',
};

const ORDER = [
  'users',
  'tutors',
  'tutor_profiles',
  'gamification',
  'enrolled_students',
  'official_students',
  'pending_registrations',
  'categories',
  'sessions',
  'available_times',
  'featured_tutors',
  'shop_items',
  'user_inventory',
  'conversations',
  'conversation_participants',
  'messages',
];

const BCRYPT = /^\$2[aby]\$\d{2}\$[./A-Za-z0-9]{53}$/;
const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const POINTS_WARN_ABOVE = 100_000;
const DAYS: Record<string, number> = {
  sun: 0, sunday: 0, mon: 1, monday: 1, tue: 2, tues: 2, tuesday: 2, wed: 3, wednesday: 3,
  thu: 4, thur: 4, thurs: 4, thursday: 4, fri: 5, friday: 5, sat: 6, saturday: 6,
};
const ICONS: [RegExp, string][] = [
  [/program|develop|code|software|web/, 'code'],
  [/design|creative|art|draw/, 'palette'],
  [/math|calcul|statist/, 'calculate'],
  [/scien|physic|chem|bio/, 'science'],
  [/language|writ|english|filipino/, 'translate'],
  [/productiv|tool|office/, 'build'],
  [/career|communicat|speak/, 'forum'],
  [/business|account|financ|market/, 'business_center'],
];
const COLORS = ['#F7A21B', '#6E5BD8', '#2E9E6B', '#E4572E', '#2D7DD2', '#C2185B', '#7CB518', '#8D6E63'];

const text = (v: SqlValue | undefined): string => (v === null || v === undefined ? '' : String(v)).trim();
const int = (v: SqlValue | undefined): number | null => {
  if (v === null || v === undefined || (typeof v === 'string' && v.trim() === '')) return null;
  const n = Number(v);
  return Number.isFinite(n) ? Math.trunc(n) : null;
};
const num = (v: SqlValue | undefined): number | null => {
  if (v === null || v === undefined || (typeof v === 'string' && v.trim() === '')) return null;
  const n = Number(v);
  return Number.isFinite(n) ? n : null;
};
const cut = (s: string, max: number) => (s.length > max ? `${s.slice(0, max - 1).trimEnd()}…` : s);
const round2 = (n: number) => Math.round(n * 100) / 100;

/** Builds every 2.0 document from the dump, in memory. Reads picture files only to see they exist. */
export function planImport(dump: SqlDump, options: ImportOptions): ImportPlan {
  const { now, timeZone: tz } = options;
  const warnings: string[] = [];
  const warn = (message: string) => warnings.push(message);
  const reports = new Map<string, TableReport>();
  const report = (table: string): TableReport => {
    let r = reports.get(table);
    if (!r) {
      r = { table, rows: dump.tables.get(table)?.rows.length ?? 0, imported: 0, skipped: {} };
      reports.set(table, r);
    }
    return r;
  };
  const skip = (table: string, reason: string) => {
    const r = report(table);
    r.skipped[reason] = (r.skipped[reason] ?? 0) + 1;
  };
  const took = (table: string) => report(table).imported++;
  const table = (name: string): SqlTable => dump.tables.get(name) ?? { name, columnTypes: new Map(), rows: [] };

  /** v1 DATETIME columns are wall-clock time in the business time zone; TIMESTAMP columns are UTC (the dump sets +00:00). */
  const dateOf = (t: SqlTable, row: Record<string, SqlValue>, col: string): Date | null => {
    const m = /^(\d{4})-(\d{2})-(\d{2})(?:[ T](\d{2}):(\d{2})(?::(\d{2}))?)?/.exec(text(row[col]));
    if (!m || m[1] === '0000') return null;
    const [y, mo, d, h = '00', mi = '00', s = '00'] = m.slice(1);
    if ((t.columnTypes.get(col) ?? 'datetime').startsWith('timestamp')) {
      return new Date(Date.UTC(Number(y), Number(mo) - 1, Number(d), Number(h), Number(mi), Number(s)));
    }
    return new Date(zonedDateTime(`${y}-${mo}-${d}`, `${h}:${mi}`, tz).getTime() + Number(s) * 1000);
  };

  const pictures: Picture[] = [];
  const pictureStats = { found: 0, missing: 0, saved: 0, unreadable: 0 };
  const missingPictures: string[] = [];
  const assetsRoot = options.assetsDir ? path.resolve(options.assetsDir) : null;
  const addPicture = (raw: string, preset: ImagePreset, target: Doc, field: Picture['field'], label: string) => {
    const rel = raw.replace(/\\/g, '/').trim();
    if (!rel || /^https?:/i.test(rel)) return;
    if (!assetsRoot) {
      pictureStats.missing++;
      return;
    }
    const file = path.resolve(assetsRoot, rel);
    // Only files inside the given folder (a path in the dump can't point anywhere else).
    if (!file.startsWith(assetsRoot + path.sep) || !existsSync(file)) {
      pictureStats.missing++;
      missingPictures.push(`${label} (${rel})`);
      return;
    }
    pictureStats.found++;
    pictures.push({ file, preset, target, field, label });
  };

  // ---------------------------------------------------------------- users, tutors, gamification
  const usersT = table('users');
  const tutorsT = table('tutors');
  const tutorRowsByUser = new Map<number, Record<string, SqlValue>>();
  const userIdByTutorId = new Map<number, number>();
  for (const row of tutorsT.rows) {
    const tid = int(row['id']);
    const uid = int(row['user_id']);
    if (tid === null || uid === null) continue;
    userIdByTutorId.set(tid, uid);
    tutorRowsByUser.set(uid, row);
  }
  const profilesByUser = new Map<number, Record<string, SqlValue>>();
  for (const row of table('tutor_profiles').rows) {
    let uid = int(row['tutor_id']);
    // tutor_profiles.tutor_id is a users.user_id in v1's data; fall back to tutors.id.
    if (uid !== null && !usersT.rows.some((u) => int(u['user_id']) === uid)) uid = userIdByTutorId.get(uid) ?? null;
    if (uid !== null) profilesByUser.set(uid, row);
  }
  const gameByUser = new Map<number, Record<string, SqlValue>>();
  for (const row of table('gamification').rows) {
    const uid = int(row['user_id']);
    if (uid !== null) gameByUser.set(uid, row);
  }

  const users: Doc[] = [];
  const userById = new Map<number, Doc>();
  const userByStudentId = new Map<string, Doc>();
  const usernames = new Set<string>();
  const referralCodes = new Set<string>();
  const passwords: ImportPlan['passwords'] = [];
  const passwordStats = { bcryptKept: 0, plainTextHashed: 0, replaced: 0 };
  const pointsLedger: Doc[] = [];

  const plannedPassword = (raw: string): PlannedPassword => {
    if (options.resetPasswords || !raw) {
      passwordStats.replaced++;
      return { kind: 'none' };
    }
    if (BCRYPT.test(raw)) {
      passwordStats.bcryptKept++;
      return { kind: 'bcrypt', hash: raw.replace(/^\$2y\$/, '$2b$') };
    }
    passwordStats.plainTextHashed++;
    return { kind: 'plain', plain: raw };
  };
  const newReferralCode = () => {
    for (;;) {
      const code = randomCode(8);
      if (!referralCodes.has(code)) {
        referralCodes.add(code);
        return code;
      }
    }
  };
  const uniqueUsername = (wanted: string, fallback: string, label: string): string => {
    const parsed = usernameSchema.safeParse(wanted);
    let name = parsed.success ? parsed.data : fallback;
    if (!parsed.success) warn(`${label}: username "${wanted}" isn't allowed in 2.0; it is now "${fallback}".`);
    if (usernames.has(name)) {
      const renamed = `${name.slice(0, 24)}.${fallback.replace(/\D/g, '') || '1'}`;
      warn(`${label}: username "${name}" is taken; it is now "${renamed}".`);
      name = renamed;
    }
    usernames.add(name);
    return name;
  };

  for (const row of usersT.rows) {
    const v1Id = int(row['user_id']);
    if (v1Id === null) {
      skip('users', 'no user ID');
      continue;
    }
    const label = `users #${v1Id}`;
    const role = text(row['role']).toLowerCase();
    if (role === 'admin') {
      skip('users', 'admin account (2.0 admins are made with npm run create-admin)');
      continue;
    }
    if (role !== 'student' && role !== 'tutor') warn(`${label}: role "${role}" unknown; imported as a learner.`);
    const isTutor = role === 'tutor';
    const tutorRow = tutorRowsByUser.get(v1Id);
    const profile = profilesByUser.get(v1Id);
    const game = gameByUser.get(v1Id);

    const username = uniqueUsername(text(row['username']), `v1.user${v1Id}`, label);
    let studentId: string | undefined = normalizeStudentId(text(row['student_id_no']));
    if (studentId && !/^[A-Z0-9]{3,20}$/.test(studentId)) {
      warn(`${label}: student ID "${studentId}" isn't valid; left empty.`);
      studentId = undefined;
    } else if (studentId && userByStudentId.has(studentId)) {
      warn(`${label}: student ID ${studentId} is already on another account; left empty.`);
      studentId = undefined;
    }
    let email: string | undefined = (text(row['email']) || text(tutorRow?.['email'])).toLowerCase() || undefined;
    if (email && !EMAIL.test(email)) {
      warn(`${label}: email "${email}" isn't valid; left empty.`);
      email = undefined;
    }
    let yearLevel: number | undefined = int(row['year_level']) ?? undefined;
    if (yearLevel !== undefined && (yearLevel < 1 || yearLevel > 6)) {
      warn(`${label}: year level ${yearLevel} isn't 1–6; left empty.`);
      yearLevel = undefined;
    }
    const createdAt = dateOf(usersT, row, 'created_at') ?? (tutorRow ? dateOf(tutorsT, tutorRow, 'created_at') : null) ?? now;

    // Points, XP and level (a v1 level is kept even if the XP is lower: levels never go down).
    const points = Math.max(0, int(game?.['points']) ?? 0);
    const xp = Math.max(0, int(game?.['xp']) ?? 0);
    const level = Math.max(1, int(game?.['level']) ?? 1, levelFor(xp, options.levelXp));
    if (points > POINTS_WARN_ABOVE) warn(`${label}: ${points.toLocaleString('en-US')} points is unusually high; check it before the real import.`);

    const doc: Doc = {
      _id: new Types.ObjectId(),
      username,
      passwordHash: '',
      ...(studentId ? { studentId } : {}),
      fullName: cut(text(row['full_name']).replace(/\s+/g, ' ') || username, 100),
      ...(email ? { email } : {}),
      ...(text(row['college']) ? { college: cut(text(row['college']), 80) } : {}),
      ...(text(row['course']) ? { course: cut(text(row['course']), 40) } : {}),
      ...(yearLevel ? { yearLevel } : {}),
      roles: isTutor ? ['learner', 'tutor'] : ['learner'],
      status: text(row['status']).toLowerCase() === 'inactive' ? 'deactivated' : 'active',
      // Every v1 password is in a dump that has been public, so everyone picks a new one.
      mustChangePassword: true,
      points,
      pointsEarned: points,
      xp,
      level,
      referral: { code: newReferralCode() },
      legacy: { v1UserId: v1Id },
      createdAt,
      updatedAt: createdAt,
    };

    const bio = text(profile?.['bio']);
    if (bio) {
      if (bio.length > 500) warn(`${label}: bio shortened to 500 characters.`);
      doc['bio'] = cut(bio, 500);
    }
    if (isTutor) {
      // First spelling wins when v1 lists a skill twice ("Java, java").
      const skills: string[] = [];
      for (const s of text(profile?.['skills']).split(',').map((v) => v.trim())) {
        if (s.length >= 2 && !skills.some((k) => k.toLowerCase() === s.toLowerCase())) skills.push(cut(s, 40));
      }
      skills.splice(10);
      const ratingCount = Math.max(0, int(tutorRow?.['rating_count']) ?? 0);
      const ratingAvg = Math.min(5, Math.max(0, num(tutorRow?.['rating']) ?? 0));
      doc['tutorProfile'] = {
        ...(bio ? { headline: cut(bio.split(/(?<=[.!?])\s/)[0] ?? bio, 120) } : {}),
        ...(skills.length ? { skills } : {}),
        ...(ratingCount > 0 ? { ratingAvg: round2(ratingAvg), ratingCount } : {}),
        sessionsDone: Math.max(0, int(tutorRow?.['successful_sessions']) ?? 0),
        approvedAt: (tutorRow ? dateOf(tutorsT, tutorRow, 'created_at') : null) ?? createdAt,
        scheduleVersion: 0,
      };
      if (!tutorRow) warn(`${label}: a tutor without a row in v1's tutors table; imported with an empty tutor profile.`);
    } else if (tutorRow) {
      warn(`${label}: has a row in v1's tutors table but the role "${role}"; imported as a learner.`);
    }
    if (text(row['apply_as_tutor']).toLowerCase() === 'p' && !isTutor) {
      warn(`${label}: had a tutor application waiting in v1; they can apply again in 2.0.`);
    }

    passwords.push({ doc, password: plannedPassword(text(row['password'])) });
    addPicture(text(row['profile_pic_url']) || text(tutorRow?.['profile_pic_asset']), IMAGE_PRESETS.avatar, doc, 'avatarPath', label);
    if (points > 0) {
      pointsLedger.push({
        _id: new Types.ObjectId(),
        user: doc._id,
        delta: points,
        reason: 'opening_balance',
        note: 'Points brought over from SkillHive 1',
        balanceAfter: points,
        idempotencyKey: `opening_balance:v1:${v1Id}`,
        createdAt: now,
        updatedAt: now,
      });
    }
    users.push(doc);
    userById.set(v1Id, doc);
    if (studentId) userByStudentId.set(studentId, doc);
    took('users');
  }
  for (const [uid] of tutorRowsByUser) (userById.has(uid) ? took : (t: string) => skip(t, 'account not imported'))('tutors');
  for (const [uid] of profilesByUser) (userById.get(uid)?.['tutorProfile'] ? took : (t: string) => skip(t, 'not an imported tutor'))('tutor_profiles');
  for (const [uid] of gameByUser) (userById.has(uid) ? took : (t: string) => skip(t, 'account not imported'))('gamification');
  const tutorUser = (v1UserId: number | null): Doc | undefined => {
    const u = v1UserId === null ? undefined : userById.get(v1UserId);
    return u && (u['roles'] as string[]).includes('tutor') ? u : undefined;
  };

  // ---------------------------------------------------------------- roster
  const roster: Doc[] = [];
  const rosterByStudentId = new Map<string, Doc>();
  const addRoster = (t: SqlTable, row: Record<string, SqlValue>, idCol: string, tableName: string) => {
    const studentId = normalizeStudentId(text(row[idCol]));
    const fullName = text(row['full_name']).replace(/\s+/g, ' ');
    if (!studentId || !/^[A-Z0-9]{3,20}$/.test(studentId)) return skip(tableName, 'no valid student ID');
    if (!fullName) return skip(tableName, 'no name');
    if (rosterByStudentId.has(studentId)) return skip(tableName, 'student ID listed twice');
    const year = int(row['year_level']);
    const active = int(row['is_active']);
    const doc: Doc = {
      _id: new Types.ObjectId(),
      studentId,
      fullName: cut(fullName, 100),
      nameTokens: nameTokens(fullName),
      ...(text(row['course']) ? { course: cut(text(row['course']), 40) } : {}),
      ...(year && year >= 1 && year <= 6 ? { yearLevel: year } : {}),
      ...(text(row['college']) ? { college: cut(text(row['college']), 80) } : {}),
      ...(text(row['section']) ? { section: cut(text(row['section']), 40) } : {}),
      active: active === null ? true : active !== 0,
      createdAt: dateOf(t, row, 'added_at') ?? now,
      updatedAt: now,
    };
    roster.push(doc);
    rosterByStudentId.set(studentId, doc);
    took(tableName);
  };
  for (const row of table('enrolled_students').rows) addRoster(table('enrolled_students'), row, 'student_id', 'enrolled_students');
  for (const row of table('official_students').rows) addRoster(table('official_students'), row, 'student_id_no', 'official_students');
  const rosterEntries: RosterEntry[] = roster.map((r) => ({
    _id: r._id,
    studentId: r['studentId'] as string,
    fullName: r['fullName'] as string,
    course: r['course'] as string | undefined,
    yearLevel: r['yearLevel'] as number | undefined,
    college: r['college'] as string | undefined,
    active: r['active'] as boolean,
  }));

  // ---------------------------------------------------------------- sign-ups still waiting
  const registrations: Doc[] = [];
  const regT = table('pending_registrations');
  for (const row of regT.rows) {
    const id = int(row['id']);
    const label = `pending_registrations #${id ?? '?'}`;
    const status = text(row['status']).toLowerCase();
    if (status !== 'pending') {
      skip('pending_registrations', status === 'approved' ? 'already approved (the account is in users, if v1 kept it)' : 'rejected');
      continue;
    }
    const studentId = normalizeStudentId(text(row['student_id']));
    const fullName = text(row['full_name']).replace(/\s+/g, ' ');
    const username = usernameSchema.safeParse(text(row['username']));
    if (!/^[A-Z0-9]{3,20}$/.test(studentId) || !fullName || !username.success) {
      skip('pending_registrations', 'student ID, name or username not usable');
      continue;
    }
    if (usernames.has(username.data) || userByStudentId.has(studentId)) {
      skip('pending_registrations', 'username or student ID already has an account');
      continue;
    }
    if (registrations.some((r) => r['username'] === username.data || r['studentId'] === studentId)) {
      skip('pending_registrations', 'waiting twice (same username or student ID)');
      continue;
    }
    let extra: Record<string, unknown> = {};
    try {
      const parsed: unknown = JSON.parse(text(row['extra']) || '{}');
      if (parsed && typeof parsed === 'object') extra = parsed as Record<string, unknown>;
    } catch {
      warn(`${label}: its extra details aren't valid JSON; ignored.`);
    }
    const course = typeof extra['course'] === 'string' ? cut(extra['course'].trim(), 40) : undefined;
    const college = typeof extra['college'] === 'string' ? cut(extra['college'].trim(), 80) : undefined;
    const yearRaw = Number(extra['year_level'] ?? extra['yearLevel']);
    const yearLevel = Number.isInteger(yearRaw) && yearRaw >= 1 && yearRaw <= 6 ? yearRaw : undefined;
    const ranked = rankRosterMatches({ studentId, fullName, course, yearLevel, college }, rosterEntries);
    const createdAt = dateOf(regT, row, 'submitted_at') ?? now;
    const doc: Doc = {
      _id: new Types.ObjectId(),
      studentId,
      fullName: cut(fullName, 100),
      ...(course ? { course } : {}),
      ...(college ? { college } : {}),
      ...(yearLevel ? { yearLevel } : {}),
      wantsToTutor: text(row['role']).toLowerCase() === 'tutor',
      username: username.data,
      passwordHash: '',
      rosterMatches: ranked.matches,
      bestScore: ranked.bestScore,
      status: 'pending',
      createdAt,
      updatedAt: createdAt,
    };
    if (text(row['document_path'])) warn(`${label}: its ID photo file isn't in the dump; the admin will see no photo.`);
    usernames.add(username.data);
    registrations.push(doc);
    passwords.push({ doc, password: plannedPassword(text(row['password_hash'])) });
    took('pending_registrations');
  }

  // ---------------------------------------------------------------- categories
  const categories: Doc[] = [];
  const categoryById = new Map<number, Doc>();
  const slugs = new Set<string>();
  const catT = table('categories');
  catT.rows.forEach((row, index) => {
    const id = int(row['id']);
    const name = cut(text(row['name']), 60);
    if (id === null || !name) return skip('categories', 'no ID or name');
    let slug = toSlug(text(row['slug']) || name);
    for (let n = 2; slugs.has(slug); n++) slug = `${toSlug(text(row['slug']) || name).slice(0, 55)}-${n}`;
    slugs.add(slug);
    const key = `${slug} ${name}`.toLowerCase();
    const description = text(row['description']);
    const doc: Doc = {
      _id: new Types.ObjectId(),
      slug,
      name,
      ...(description && description !== name ? { description: cut(description, 300) } : {}),
      icon: ICONS.find(([re]) => re.test(key))?.[1] ?? 'hexagon',
      color: COLORS[index % COLORS.length],
      sortOrder: index,
      active: true,
      legacy: { v1CategoryId: id },
      createdAt: dateOf(catT, row, 'created_at') ?? now,
      updatedAt: now,
    };
    categories.push(doc);
    categoryById.set(id, doc);
    took('categories');
  });

  // ---------------------------------------------------------------- sessions
  const sessions: Doc[] = [];
  const sessionById = new Map<number, Doc>();
  const tutorCategories = new Map<Doc, Set<Types.ObjectId>>();
  const sesT = table('sessions');
  for (const row of sesT.rows) {
    const id = int(row['session_id']);
    const label = `sessions #${id ?? '?'}`;
    const tutor = tutorUser(int(row['tutor_id']));
    const category = categoryById.get(int(row['category_id']) ?? -1);
    const title = cut(text(row['title']), 80);
    const price = num(row['price']);
    if (id === null) {
      skip('sessions', 'no ID');
      continue;
    }
    if (!tutor) {
      skip('sessions', 'tutor not imported');
      continue;
    }
    if (!category) {
      skip('sessions', 'category not imported');
      continue;
    }
    if (!title) {
      skip('sessions', 'no title');
      continue;
    }
    if (price === null || Math.round(price) < 1) {
      skip('sessions', 'no usable price');
      continue;
    }
    let priceHoney = Math.round(price);
    if (priceHoney > 10_000) {
      warn(`${label}: price ${priceHoney} lowered to the 2.0 maximum of 10,000 Honey.`);
      priceHoney = 10_000;
    }
    const skills = text(row['skill_tag']) ? [cut(text(row['skill_tag']), 40)] : [];
    const ratingCount = Math.max(0, int(row['rating_count']) ?? 0);
    const createdAt = dateOf(sesT, row, 'session_date') ?? now;
    const doc: Doc = {
      _id: new Types.ObjectId(),
      tutor: tutor._id,
      category: category._id,
      title,
      description: '',
      skills,
      priceHoney,
      ...(ratingCount > 0 ? { ratingAvg: round2(Math.min(5, Math.max(0, num(row['rating']) ?? 0))), ratingCount } : {}),
      completedCount: Math.max(0, int(row['successful_sessions']) ?? 0),
      active: true,
      searchText: buildSearchText({ title, skills, description: '' }, tutor['fullName'] as string),
      legacy: { v1SessionId: id },
      createdAt,
      updatedAt: createdAt,
    };
    sessions.push(doc);
    sessionById.set(id, doc);
    let cats = tutorCategories.get(tutor);
    if (!cats) tutorCategories.set(tutor, (cats = new Set()));
    cats.add(category._id);
    took('sessions');
  }
  for (const [tutor, cats] of tutorCategories) {
    (tutor['tutorProfile'] as Record<string, unknown>)['categories'] = [...cats];
  }

  // ---------------------------------------------------------------- weekly times → dated slots
  const slots: Doc[] = [];
  const planned = new Map<Doc, { start: number; end: number }[]>();
  const today = localDate(now, tz);
  const todayWeekday = localParts(now, tz).weekday;
  const leadMs = 60 * 60_000; // never a slot that starts within the hour of the import
  const maxAhead = now.getTime() + 90 * 24 * 60 * 60_000;
  for (const row of table('available_times').rows) {
    const id = int(row['id']);
    const label = `available_times #${id ?? '?'}`;
    const sessionId = int(row['session_id']);
    if (sessionId === null) {
      skip('available_times', 'no session');
      continue;
    }
    const session = sessionById.get(sessionId);
    if (!session) {
      skip('available_times', 'session not imported');
      continue;
    }
    const tutor = users.find((u) => u._id.equals(session['tutor'] as Types.ObjectId))!;
    const listedTutor = userById.get(int(row['user_id']) ?? -1);
    if (listedTutor && listedTutor !== tutor) {
      warn(`${label}: v1 lists another tutor than its session's; it goes to the session's tutor (${tutor['username'] as string}).`);
    }
    if (tutor['status'] !== 'active') {
      skip('available_times', 'tutor deactivated');
      continue;
    }
    const weekday = DAYS[text(row['day']).toLowerCase()];
    const time = /^(\d{1,2}):(\d{2})\s*-\s*(\d{1,2}):(\d{2})$/.exec(text(row['time']));
    if (weekday === undefined || !time) {
      skip('available_times', 'day or time not readable');
      continue;
    }
    const [sh, sm, eh, em] = time.slice(1).map(Number) as [number, number, number, number];
    const minutes = eh * 60 + em - (sh * 60 + sm);
    if (sh > 23 || eh > 23 || sm > 59 || em > 59 || minutes < 15 || minutes > 240) {
      skip('available_times', 'time not usable (15 minutes to 4 hours, same day)');
      continue;
    }
    const limit = seatLimitFor(options.seatTiers, tutor['level'] as number, options.videoCallMaxPeople).online.maxSeats;
    let capacity = Math.max(1, int(row['capacity']) ?? 1);
    if (capacity > limit) {
      warn(`${label}: ${capacity} seats lowered to ${limit}, the most a level ${tutor['level'] as number} tutor can open online.`);
      capacity = limit;
    }
    const startTime = `${String(sh).padStart(2, '0')}:${String(sm).padStart(2, '0')}`;
    const topic = cut(text(row['topic_title']), 200);
    let first = (weekday - todayWeekday + 7) % 7;
    if (zonedDateTime(shiftDate(today, first), startTime, tz).getTime() < now.getTime() + leadMs) first += 7;
    let made = 0;
    for (let w = 0; w < options.weeks; w++) {
      const startsAt = zonedDateTime(shiftDate(today, first + w * 7), startTime, tz);
      const endsAt = new Date(startsAt.getTime() + minutes * 60_000);
      if (startsAt.getTime() > maxAhead) break;
      const mine = planned.get(tutor) ?? [];
      if (mine.some((p) => p.start < endsAt.getTime() && p.end > startsAt.getTime())) {
        warn(`${label}: the ${localDate(startsAt, tz)} slot overlaps another of ${tutor['username'] as string}'s; left out.`);
        continue;
      }
      mine.push({ start: startsAt.getTime(), end: endsAt.getTime() });
      planned.set(tutor, mine);
      slots.push({
        _id: new Types.ObjectId(),
        session: session._id,
        tutor: tutor._id,
        startsAt,
        endsAt,
        ...(topic ? { topic } : {}),
        mode: 'online',
        capacity,
        bookedCount: 0,
        status: 'scheduled',
        createdAt: now,
        updatedAt: now,
      });
      made++;
    }
    if (made > 0) took('available_times');
    else skip('available_times', 'every date overlapped');
  }
  if (table('available_times').rows.length) {
    report('available_times').note = `each weekly time becomes its next ${options.weeks} dated slot${options.weeks === 1 ? '' : 's'}; seats start empty`;
  }

  // ---------------------------------------------------------------- featured tutors
  const featured: Doc[] = [];
  const featT = table('featured_tutors');
  for (const row of featT.rows) {
    // featured_tutors.tutor_id is a tutors.id (v1's second ID for a person).
    const tutor = tutorUser(userIdByTutorId.get(int(row['tutor_id']) ?? -1) ?? null);
    const category = categoryById.get(int(row['category_id']) ?? -1);
    if (!tutor || !category) {
      skip('featured_tutors', !tutor ? 'tutor not imported' : 'category not imported');
      continue;
    }
    if (featured.some((f) => (f['tutor'] as Types.ObjectId).equals(tutor._id) && (f['category'] as Types.ObjectId).equals(category._id))) {
      skip('featured_tutors', 'listed twice');
      continue;
    }
    if (tutor['status'] !== 'active') warn(`featured_tutors #${text(row['id'])}: ${tutor['username'] as string} is deactivated, so the pick won't show.`);
    const startsAt = dateOf(featT, row, 'starts_at');
    const endsAt = dateOf(featT, row, 'ends_at');
    featured.push({
      _id: new Types.ObjectId(),
      category: category._id,
      tutor: tutor._id,
      sortOrder: int(row['position']) ?? 0,
      active: int(row['active']) !== 0,
      ...(startsAt ? { startsAt } : {}),
      ...(endsAt && (!startsAt || endsAt > startsAt) ? { endsAt } : {}),
      createdAt: dateOf(featT, row, 'created_at') ?? now,
      updatedAt: now,
    });
    took('featured_tutors');
  }

  // ---------------------------------------------------------------- shop
  const shopItems: Doc[] = [];
  const shopById = new Map<number, Doc>();
  const expiredItems = new Set<Doc>();
  const shopT = table('shop_items');
  for (const row of shopT.rows) {
    const id = int(row['item_id']);
    const kind = text(row['type']).toLowerCase();
    const name = cut(text(row['name']), 80);
    if (id === null || !name) {
      skip('shop_items', 'no ID or name');
      continue;
    }
    if (kind !== 'border' && kind !== 'badge' && kind !== 'voucher') {
      skip('shop_items', 'kind not in 2.0 (only borders, badges and vouchers)');
      continue;
    }
    let voucher: Record<string, unknown> | undefined;
    if (kind === 'voucher') {
      const type = text(row['discount_type']).toLowerCase();
      const value = Math.round(num(row['discount_value']) ?? 0);
      const code = cut(text(row['voucher_code']).toUpperCase(), 30);
      if (type === 'percent' && value >= 1) voucher = { percentOff: Math.min(100, value) };
      else if (type === 'fixed' && value >= 1) voucher = { honeyOff: value };
      else {
        skip('shop_items', 'voucher without a discount');
        continue;
      }
      if (code) voucher['code'] = code;
    }
    const expires = dateOf(shopT, row, 'expires_at');
    const expired = expires !== null && expires <= now;
    const description = text(row['description']);
    const doc: Doc = {
      _id: new Types.ObjectId(),
      kind,
      name,
      ...(description ? { description: cut(description, 300) } : {}),
      pricePoints: Math.max(0, int(row['cost']) ?? 0),
      minLevel: Math.max(1, int(row['level_required']) ?? 1),
      ...(voucher ? { voucher } : {}),
      active: int(row['active']) !== 0 && !expired,
      sortOrder: id,
      createdAt: now,
      updatedAt: now,
    };
    if (expired) expiredItems.add(doc);
    addPicture(text(row['image_url']), IMAGE_PRESETS.shopItem, doc, 'imagePath', `shop_items #${id}`);
    shopItems.push(doc);
    shopById.set(id, doc);
    took('shop_items');
  }
  if (expiredItems.size) {
    warn(`${expiredItems.size} shop item${expiredItems.size === 1 ? '' : 's'} had ended in v1 (expires_at passed); imported switched off. 2.0 vouchers have no end date, so turn them on in the admin app only if you want them sold again.`);
  }

  // ---------------------------------------------------------------- inventory
  const inventory: Doc[] = [];
  const ownedKeys = new Set<string>();
  const invT = table('user_inventory');
  const inventoryByUserItem = new Map<string, Doc>();
  const inUseByUser = new Map<string, { border?: Doc; badge?: Doc }>();
  for (const row of invT.rows) {
    const owner = userById.get(int(row['user_id']) ?? -1);
    const item = shopById.get(int(row['item_id']) ?? -1);
    if (!owner) {
      skip('user_inventory', 'owner not imported');
      continue;
    }
    if (!item) {
      skip('user_inventory', 'item not imported');
      continue;
    }
    const kind = item['kind'] as string;
    const ownedAt = dateOf(invT, row, 'owned_at') ?? now;
    const doc: Doc = {
      _id: new Types.ObjectId(),
      owner: owner._id,
      item: item._id,
      kind,
      name: item['name'],
      status: 'owned',
      createdAt: ownedAt,
      updatedAt: ownedAt,
    };
    if (kind === 'voucher') {
      if (dateOf(invT, row, 'used_at')) {
        skip('user_inventory', 'voucher already used on a v1 booking');
        continue;
      }
      if (expiredItems.has(item)) {
        skip('user_inventory', 'voucher had ended in v1');
        continue;
      }
      doc['voucher'] = { ...(item['voucher'] as Record<string, unknown>) };
    } else {
      const ownedKey = `${String(owner._id)}:${String(item._id)}`;
      if (ownedKeys.has(ownedKey)) {
        skip('user_inventory', 'owned twice in v1 (kept once)');
        continue;
      }
      ownedKeys.add(ownedKey);
      doc['ownedKey'] = ownedKey;
      inventoryByUserItem.set(`${String(owner._id)}:${int(row['item_id'])}`, doc);
      if (text(row['on_use']) === '1') {
        const worn = inUseByUser.get(String(owner._id)) ?? {};
        worn[kind as 'border' | 'badge'] ??= doc;
        inUseByUser.set(String(owner._id), worn);
      }
    }
    inventory.push(doc);
    took('user_inventory');
  }
  // What each user wears: v1's current_border / current_badge (shop item IDs) if they own it, else what v1 marked in use.
  for (const row of usersT.rows) {
    const user = userById.get(int(row['user_id']) ?? -1);
    if (!user) continue;
    const equipped: Record<string, unknown> = {};
    for (const kind of ['border', 'badge'] as const) {
      const wanted = int(row[`current_${kind}`]);
      const inv =
        (wanted ? inventoryByUserItem.get(`${String(user._id)}:${wanted}`) : undefined) ?? inUseByUser.get(String(user._id))?.[kind];
      if (inv && inv['kind'] === kind) equipped[kind] = { item: inv._id, name: inv['name'] };
    }
    if (Object.keys(equipped).length) user['equipped'] = equipped;
  }

  // ---------------------------------------------------------------- chats
  const conversations: Doc[] = [];
  const messages: Doc[] = [];
  const convT = table('conversations');
  const membersByConv = new Map<number, Set<number>>();
  for (const row of table('conversation_participants').rows) {
    const c = int(row['conversation_id']);
    const u = int(row['user_id']);
    if (c === null || u === null) continue;
    let set = membersByConv.get(c);
    if (!set) membersByConv.set(c, (set = new Set()));
    set.add(u);
  }
  const convByV1 = new Map<number, Doc>();
  const convByKey = new Map<string, Doc>();
  for (const row of convT.rows) {
    const id = int(row['conversation_id']);
    if (id === null) continue;
    if (text(row['type']).toLowerCase() === 'group') {
      skip('conversations', 'group chat (2.0 has none)');
      continue;
    }
    const members = [...(membersByConv.get(id) ?? [])];
    const people = members.map((m) => userById.get(m));
    if (members.length !== 2 || people.some((p) => !p)) {
      skip('conversations', members.length !== 2 ? 'not exactly two people' : 'someone in it was not imported');
      continue;
    }
    const pair = people.map((p) => String(p!._id)).sort();
    const key = `direct:${pair[0]}:${pair[1]}`;
    const existing = convByKey.get(key);
    if (existing) {
      warn(`conversations #${id}: a second chat between the same two people; merged into one.`);
      convByV1.set(id, existing);
      took('conversations');
      continue;
    }
    const createdAt = dateOf(convT, row, 'created_at') ?? now;
    const doc: Doc = {
      _id: new Types.ObjectId(),
      type: 'direct',
      key,
      participants: pair.map((p) => new Types.ObjectId(p)),
      unread: {},
      lastActivityAt: createdAt,
      createdAt,
      updatedAt: createdAt,
    };
    conversations.push(doc);
    convByKey.set(key, doc);
    convByV1.set(id, doc);
    took('conversations');
  }
  for (const [id, members] of membersByConv) {
    for (let k = 0; k < members.size; k++) (convByV1.has(id) ? took : (t: string) => skip(t, 'chat not imported'))('conversation_participants');
  }

  const msgT = table('messages');
  const ordered = [...msgT.rows].sort((a, b) => (int(a['id']) ?? 0) - (int(b['id']) ?? 0));
  const timeId = timeOrderedIds();
  const lastSeen = new Map<Doc, string>();
  for (const row of ordered) {
    const id = int(row['id']);
    let conv = convByV1.get(int(row['conversation_id']) ?? -1);
    const sender = userById.get(int(row['from_user_id']) ?? -1);
    if (!conv && int(row['conversation_id']) === null && sender) {
      const other = userById.get(int(row['to_user_id']) ?? -1);
      if (other) {
        const pair = [String(sender._id), String(other._id)].sort();
        conv = convByKey.get(`direct:${pair[0]}:${pair[1]}`);
      }
    }
    if (!conv) {
      skip('messages', 'chat not imported');
      continue;
    }
    if (!sender || !(conv['participants'] as Types.ObjectId[]).some((p) => p.equals(sender._id))) {
      skip('messages', 'sender not in the chat');
      continue;
    }
    if (int(row['is_deleted']) === 1) {
      skip('messages', 'deleted in v1');
      continue;
    }
    const contentType = text(row['content_type']).toLowerCase();
    if (contentType && contentType !== 'text') {
      skip('messages', 'not a text message');
      continue;
    }
    let body = text(row['content']);
    if (!body) {
      skip('messages', 'empty');
      continue;
    }
    if (body.length > 2000) {
      warn(`messages #${id}: shortened to 2,000 characters.`);
      body = cut(body, 2000);
    }
    const createdAt = dateOf(msgT, row, 'created_at') ?? now;
    const fingerprint = `${String(sender._id)}|${createdAt.getTime()}|${body}`;
    if (lastSeen.get(conv) === fingerprint) {
      skip('messages', 'saved twice by v1 (kept once)');
      continue;
    }
    lastSeen.set(conv, fingerprint);
    const doc: Doc = {
      _id: timeId(createdAt),
      conversation: conv._id,
      sender: sender._id,
      kind: 'text',
      body,
      clientId: `v1-${id ?? messages.length}`,
      // Old history counts as read, so nobody starts 2.0 with a pile of unread chats.
      readBy: [...(conv['participants'] as Types.ObjectId[])],
      createdAt,
      updatedAt: createdAt,
    };
    messages.push(doc);
    const last = conv['lastMessage'] as { at: Date } | undefined;
    if (!last || createdAt >= last.at) {
      conv['lastMessage'] = { id: doc._id, sender: sender._id, kind: 'text', preview: previewOf({ kind: 'text', body, sessionRequest: undefined }), at: createdAt };
    }
    if (createdAt > (conv['lastActivityAt'] as Date)) conv['lastActivityAt'] = createdAt;
    took('messages');
  }

  if (missingPictures.length) {
    warn(`${missingPictures.length} picture${missingPictures.length === 1 ? '' : 's'} not found under ${assetsRoot}: ${missingPictures.slice(0, 5).join(', ')}${missingPictures.length > 5 ? ', …' : ''}.`);
  } else if (!assetsRoot && pictureStats.missing) {
    warn(`${pictureStats.missing} v1 pictures (avatars, shop art) weren't imported: give --assets <folder of a SkillHive 1 checkout> to bring them.`);
  }
  if (passwordStats.plainTextHashed && !options.resetPasswords) {
    warn(`${passwordStats.plainTextHashed} account${passwordStats.plainTextHashed === 1 ? ' has its' : 's have their'} v1 password stored in plain text in the dump. Anyone who has seen the dump can sign in as them until they change it. Use --reset-passwords for the real import unless the dump was never public.`);
  }

  // ---------------------------------------------------------------- report
  for (const name of dump.tables.keys()) {
    const r = report(name);
    if (NOT_CARRIED[name] !== undefined) {
      r.note = NOT_CARRIED[name];
      if (r.rows > 0) r.skipped['not carried over'] = r.rows;
    } else if (MERGED_INTO[name] !== undefined) r.note = MERGED_INTO[name];
    else if (!ORDER.includes(name)) {
      r.note = 'not known to the importer';
      if (r.rows > 0) r.skipped['unknown table'] = r.rows;
    }
  }
  const rank = (t: string) => (ORDER.includes(t) ? ORDER.indexOf(t) : ORDER.length + (NOT_CARRIED[t] !== undefined ? 0 : 1));
  const docs = { categories, users, roster, registrations, sessions, slots, featured, shopItems, inventory, pointsLedger, conversations, messages };
  return {
    report: {
      dryRun: true,
      conflictBlocks: dump.conflictBlocks,
      tables: [...reports.values()].sort((a, b) => rank(a.table) - rank(b.table) || a.table.localeCompare(b.table)),
      created: {
        users: users.length,
        rosterStudents: roster.length,
        registrations: registrations.length,
        categories: categories.length,
        sessions: sessions.length,
        slots: slots.length,
        featuredTutors: featured.length,
        shopItems: shopItems.length,
        inventoryItems: inventory.length,
        pointsLedger: pointsLedger.length,
        conversations: conversations.length,
        messages: messages.length,
      },
      passwords: passwordStats,
      pictures: pictureStats,
      warnings,
    },
    docs,
    passwords,
    pictures,
  };
}

/** ObjectIds that sort by the given time (messages are paged by _id), unique within one import. */
function timeOrderedIds(): (at: Date) => Types.ObjectId {
  const middle = randomBytes(5).toString('hex');
  let counter = 0;
  return (at: Date) => {
    counter = (counter + 1) % 0xffffff;
    const seconds = Math.max(0, Math.floor(at.getTime() / 1000)).toString(16).padStart(8, '0');
    return new Types.ObjectId(`${seconds}${middle}${counter.toString(16).padStart(6, '0')}`);
  };
}

/** Why the database can't take an import: it must be new (admin accounts and missions are fine). */
export async function targetProblems(): Promise<string[]> {
  const checks: [string, () => Promise<number>][] = [
    ['student or tutor accounts', () => User.countDocuments({ roles: { $in: ['learner', 'tutor'] } })],
    ['sign-ups', () => Registration.estimatedDocumentCount()],
    ['roster students', () => RosterStudent.estimatedDocumentCount()],
    ['categories', () => Category.estimatedDocumentCount()],
    ['sessions', () => TutoringSession.estimatedDocumentCount()],
    ['slots', () => Slot.estimatedDocumentCount()],
    ['bookings', () => Booking.estimatedDocumentCount()],
    ['reviews', () => Review.estimatedDocumentCount()],
    ['featured tutors', () => FeaturedTutor.estimatedDocumentCount()],
    ['shop items', () => ShopItem.estimatedDocumentCount()],
    ['inventory items', () => InventoryItem.estimatedDocumentCount()],
    ['chats', () => Conversation.estimatedDocumentCount()],
    ['messages', () => Message.estimatedDocumentCount()],
    ['points ledger lines', () => PointsEntry.estimatedDocumentCount()],
    ['Honey ledger lines', () => HoneyTransaction.estimatedDocumentCount()],
  ];
  const problems: string[] = [];
  for (const [label, count] of checks) {
    const n = await count();
    if (n > 0) problems.push(`${n} ${label}`);
  }
  return problems;
}

/**
 * Writes a plan: all of it or nothing. Refuses a database that already has SkillHive data, so
 * an import can't be run twice or mixed with demo data.
 */
export async function applyImport(deps: Deps, plan: ImportPlan): Promise<ImportReport> {
  const problems = await targetProblems();
  if (problems.length) {
    throw new ImportError(`The database already has SkillHive data (${problems.join(', ')}). Import into a new, empty database.`, { problems });
  }
  const report: ImportReport = structuredClone({ ...plan.report, dryRun: false });
  const { users, registrations } = plan.docs;

  // Existing accounts (admins made before the import) keep their usernames, student IDs and codes.
  const existing = await User.find({}).select({ username: 1, studentId: 1, 'referral.code': 1 }).lean();
  const taken = new Set(existing.map((u) => u.username));
  const studentIds = new Set(existing.map((u) => u.studentId).filter(Boolean));
  const codes = new Set(existing.map((u) => u.referral?.code).filter(Boolean));
  for (const doc of [...users, ...registrations]) {
    const name = doc['username'] as string;
    if (taken.has(name)) {
      const renamed = `${name.slice(0, 26)}.v1`;
      report.warnings.push(`"${name}" is already an admin account here; the imported one is now "${renamed}".`);
      doc['username'] = renamed;
    }
  }
  for (const doc of users) {
    const studentId = doc['studentId'] as string | undefined;
    if (studentId && studentIds.has(studentId)) {
      report.warnings.push(`Student ID ${studentId} is already on an admin account here; the imported "${doc['username'] as string}" is left without one.`);
      delete doc['studentId'];
    }
  }
  for (const doc of users) {
    const referral = doc['referral'] as { code: string };
    while (codes.has(referral.code)) referral.code = randomCode(8);
  }

  for (const { doc, password } of plan.passwords) {
    doc['passwordHash'] =
      password.kind === 'bcrypt'
        ? password.hash
        : await hashPassword(password.kind === 'plain' ? password.plain : randomToken(24), deps.config.auth.bcryptRounds);
  }

  const saved: string[] = [];
  try {
    for (const pic of plan.pictures) {
      try {
        const stored = await deps.storage.saveImage(await readFile(pic.file), pic.preset);
        saved.push(stored);
        pic.target[pic.field] = stored;
        report.pictures.saved++;
      } catch {
        report.pictures.unreadable++;
        report.warnings.push(`${pic.label}: its picture couldn't be read as an image; left out.`);
      }
    }
    // Inventory and worn items carry a copy of the shop item's picture.
    const shopById = new Map(plan.docs.shopItems.map((s) => [String(s._id), s]));
    const invById = new Map(plan.docs.inventory.map((i) => [String(i._id), i]));
    for (const inv of plan.docs.inventory) {
      const image = shopById.get(String(inv['item']))?.['imagePath'];
      if (image) inv['imagePath'] = image;
    }
    for (const user of users) {
      const equipped = user['equipped'] as Record<string, Record<string, unknown>> | undefined;
      for (const worn of Object.values(equipped ?? {})) {
        const image = invById.get(String(worn['item']))?.['imagePath'];
        if (image) worn['imagePath'] = image;
      }
    }

    const d = plan.docs;
    await withTransaction(async (session) => {
      const write = async (model: { insertMany: (docs: Doc[], opts: object) => Promise<unknown> }, docs: Doc[]) => {
        if (docs.length) await model.insertMany(docs, { session });
      };
      await write(Category, d.categories);
      await write(User, d.users);
      await write(RosterStudent, d.roster);
      await write(Registration, d.registrations);
      await write(TutoringSession, d.sessions);
      await write(Slot, d.slots);
      await write(FeaturedTutor, d.featured);
      await write(ShopItem, d.shopItems);
      await write(InventoryItem, d.inventory);
      await write(PointsEntry, d.pointsLedger);
      await write(Conversation, d.conversations);
      await write(Message, d.messages);
    });
  } catch (err) {
    for (const s of saved) await deps.storage.remove(s);
    throw err;
  }

  // Imported sessions with times go into the feed (FEED_PLAN), as if posted when they were made.
  await backfillPosts();

  await recordAudit({
    action: 'import.v1',
    details: { created: report.created, passwords: report.passwords, pictures: report.pictures, warnings: report.warnings.length },
  });
  return report;
}
