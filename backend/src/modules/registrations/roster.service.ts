import type { Types } from 'mongoose';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { duplicateKeyField } from '../../db/errors.js';
import { CsvError, parseCsv, toCsv } from '../../lib/csv.js';
import { badRequest, conflict, notFound } from '../../lib/errors.js';
import { escapeRegex, nameTokens, normalizeStudentId } from '../../lib/text.js';
import { pageSchema, toPage, type Page } from '../../http/validate.js';
import { Registration } from '../../models/registration.js';
import { RosterStudent, type RosterStudentDoc } from '../../models/roster-student.js';
import type { AdminContext } from '../admin/context.js';
import { recordAudit } from '../audit/audit.service.js';
import { findRosterMatches } from './matching.js';

/**
 * The school roster ("Enrolled students"): sign-ups are matched against it. Admins import it
 * from a CSV each term (upsert by student ID), edit single entries, and every change re-scores
 * the sign-ups still waiting for review.
 */

const MAX_ROWS = 20_000;

const STUDENT_ID = /^[A-Z0-9]{3,20}$/;

const optionalText = (max: number) => z.string().trim().max(max).optional();

export const rosterListSchema = pageSchema.extend({
  q: z.string().trim().max(100).optional(),
  active: z.enum(['true', 'false', 'all']).default('all'),
  college: z.string().trim().max(80).optional(),
});

const rosterFields = {
  studentId: z
    .string()
    .trim()
    .transform(normalizeStudentId)
    .pipe(z.string().regex(STUDENT_ID, 'Student IDs are 3 to 20 letters and digits.')),
  fullName: z.string().trim().min(3).max(100),
  course: optionalText(40),
  yearLevel: z.number().int().min(1).max(6).optional(),
  college: optionalText(80),
  section: optionalText(40),
  active: z.boolean().optional(),
};
export const createRosterSchema = z.object(rosterFields).strict();
export const updateRosterSchema = z.object(rosterFields).partial().strict();

export const importOptionsSchema = z.object({
  dryRun: z.stringbool().default(false),
  /** Entries missing from the file are marked inactive (a new term's full roster). */
  deactivateMissing: z.stringbool().default(false),
});

export interface RosterView {
  id: string;
  studentId: string;
  fullName: string;
  course?: string;
  yearLevel?: number;
  college?: string;
  section?: string;
  active: boolean;
  updatedAt?: string;
}

function toRosterView(r: RosterStudentDoc & { updatedAt?: Date }): RosterView {
  return {
    id: String(r._id),
    studentId: r.studentId,
    fullName: r.fullName,
    course: r.course ?? undefined,
    yearLevel: r.yearLevel ?? undefined,
    college: r.college ?? undefined,
    section: r.section ?? undefined,
    active: r.active,
    updatedAt: r.updatedAt?.toISOString(),
  };
}

export async function listRoster(query: z.infer<typeof rosterListSchema>): Promise<Page<RosterView> & { total: number }> {
  const filter: Record<string, unknown> = {};
  if (query.active !== 'all') filter['active'] = query.active === 'true';
  if (query.college) filter['college'] = { $regex: `^${escapeRegex(query.college)}$`, $options: 'i' };
  if (query.q) filter['$or'] = [{ studentId: normalizeStudentId(query.q) }, { fullName: { $regex: escapeRegex(query.q), $options: 'i' } }];
  const [rows, total] = await Promise.all([
    RosterStudent.find(filter)
      .sort({ fullName: 1, _id: 1 })
      .skip((query.page - 1) * query.limit)
      .limit(query.limit + 1)
      .lean(),
    RosterStudent.countDocuments(filter),
  ]);
  return { ...toPage(rows.map(toRosterView), query), total };
}

const duplicateStudentId = () => conflict('student_id_exists', 'Another roster entry already has this student ID.');

export async function createRosterEntry(deps: Deps, input: z.infer<typeof createRosterSchema>, ctx: AdminContext): Promise<RosterView> {
  let created;
  try {
    [created] = await RosterStudent.create([{ ...input, nameTokens: nameTokens(input.fullName) }]);
  } catch (err) {
    if (duplicateKeyField(err) === 'studentId') throw duplicateStudentId();
    throw err;
  }
  if (!created) throw new Error('Nothing was created');
  await recordAudit({
    actor: ctx.adminId,
    actorRoles: ['admin'],
    action: 'roster.created',
    target: { kind: 'rosterStudent', id: created._id },
    details: { studentId: input.studentId },
    ...ctx.meta,
  });
  await rematchPending(deps);
  return toRosterView(created.toObject());
}

export async function updateRosterEntry(
  deps: Deps,
  id: Types.ObjectId,
  input: z.infer<typeof updateRosterSchema>,
  ctx: AdminContext,
): Promise<RosterView> {
  const set: Record<string, unknown> = { ...input };
  if (Object.keys(set).length === 0) throw badRequest('nothing_to_change', 'Change at least one field.');
  if (input.fullName) set['nameTokens'] = nameTokens(input.fullName);
  let before;
  try {
    before = await RosterStudent.findByIdAndUpdate(id, { $set: set }, { runValidators: true }).lean();
  } catch (err) {
    if (duplicateKeyField(err) === 'studentId') throw duplicateStudentId();
    throw err;
  }
  if (!before) throw notFound('Roster entry not found.');
  await recordAudit({
    actor: ctx.adminId,
    actorRoles: ['admin'],
    action: 'roster.updated',
    target: { kind: 'rosterStudent', id },
    details: { changes: input, studentId: before.studentId },
    ...ctx.meta,
  });
  await rematchPending(deps);
  return toRosterView((await RosterStudent.findById(id).lean())!);
}

/** Re-scores every pending sign-up against the roster as it is now. Returns how many changed. */
export async function rematchPending(deps: Deps): Promise<number> {
  let changed = 0;
  const pending = Registration.find({ status: 'pending' })
    .select({ studentId: 1, fullName: 1, course: 1, yearLevel: 1, college: 1, rosterMatches: 1, bestScore: 1 })
    .lean()
    .cursor();
  for await (const reg of pending) {
    try {
      const { matches, bestScore } = await findRosterMatches(reg);
      const same =
        bestScore === reg.bestScore &&
        matches.length === reg.rosterMatches.length &&
        matches.every((m, i) => m.roster.equals(reg.rosterMatches[i]!.roster) && m.score === reg.rosterMatches[i]!.score);
      if (same) continue;
      await Registration.updateOne({ _id: reg._id, status: 'pending' }, { $set: { rosterMatches: matches, bestScore } });
      changed += 1;
    } catch (err) {
      deps.logger.warn({ err, registrationId: String(reg._id) }, 'sign-up not re-matched');
    }
  }
  if (changed > 0) deps.realtime.toAdmins('registrations:changed', { rematched: changed });
  return changed;
}

// ---------------------------------------------------------------------------------------------
// CSV import

/** Header spellings accepted for each field (compared lower-case, letters and digits only). */
const HEADERS: Record<keyof typeof rosterFields, string[]> = {
  studentId: ['studentid', 'studentno', 'studentnumber', 'idno', 'idnumber', 'id'],
  fullName: ['fullname', 'name', 'studentname'],
  course: ['course', 'program', 'programme'],
  yearLevel: ['yearlevel', 'year', 'yr'],
  college: ['college', 'department', 'dept'],
  section: ['section', 'block'],
  active: ['active', 'enrolled', 'status'],
};

export const ROSTER_TEMPLATE = toCsv(
  ['studentId', 'fullName', 'course', 'yearLevel', 'college', 'section', 'active'],
  [
    ['2024-00001', 'Juan Dela Cruz', 'BSIT', 2, 'CCS', '2A', 'yes'],
    ['2023-00042', 'Maria Clara Santos', 'BSN', 3, 'CON', '3B', 'yes'],
  ],
);

const TRUE_WORDS = new Set(['yes', 'y', 'true', '1', 'active', 'enrolled']);
const FALSE_WORDS = new Set(['no', 'n', 'false', '0', 'inactive', 'dropped', 'not enrolled', 'withdrawn']);

export interface ImportReport {
  dryRun: boolean;
  rows: number;
  created: number;
  updated: number;
  unchanged: number;
  deactivated: number;
  /** Lines that were skipped, with why (line numbers count the header as line 1). */
  errors: { line: number; message: string }[];
  /** Pending sign-ups whose roster matches changed. */
  rematched: number;
}

interface ImportRow {
  line: number;
  studentId: string;
  fullName: string;
  course?: string;
  yearLevel?: number;
  college?: string;
  section?: string;
  active: boolean;
}

function parseYear(raw: string): number | undefined | 'invalid' {
  if (!raw) return undefined;
  const digit = /([1-6])/.exec(raw);
  return digit ? Number(digit[1]) : 'invalid';
}

function readRows(text: string): { rows: ImportRow[]; errors: ImportReport['errors'] } {
  let table;
  try {
    table = parseCsv(text);
  } catch (err) {
    if (err instanceof CsvError) throw badRequest('invalid_csv', `The file isn't valid CSV (line ${err.line}): ${err.message}`);
    throw err;
  }
  const column = new Map<keyof typeof rosterFields, number>();
  table.header.forEach((h, i) => {
    const key = h.toLowerCase().replace(/[^a-z0-9]/g, '');
    for (const [field, names] of Object.entries(HEADERS) as [keyof typeof rosterFields, string[]][]) {
      if (names.includes(key) && !column.has(field)) column.set(field, i);
    }
  });
  const missing = (['studentId', 'fullName'] as const).filter((f) => !column.has(f));
  if (missing.length > 0) {
    throw badRequest('csv_missing_columns', `The first line must name the columns; missing: ${missing.join(', ')}. Download the template to see the layout.`, {
      missing,
    });
  }
  if (table.rows.length > MAX_ROWS) throw badRequest('csv_too_many_rows', `Import at most ${MAX_ROWS} students per file.`);

  const rows: ImportRow[] = [];
  const errors: ImportReport['errors'] = [];
  const seen = new Map<string, number>();
  for (const { line, cells } of table.rows) {
    const cell = (f: keyof typeof rosterFields) => {
      const i = column.get(f);
      return i === undefined ? '' : (cells[i] ?? '').trim();
    };
    const studentId = normalizeStudentId(cell('studentId'));
    const fullName = cell('fullName').replace(/\s+/g, ' ');
    const year = parseYear(cell('yearLevel'));
    const activeRaw = cell('active').toLowerCase();
    const problems: string[] = [];
    if (!STUDENT_ID.test(studentId)) problems.push('student ID must be 3 to 20 letters and digits');
    if (fullName.length < 3 || fullName.length > 100) problems.push('name must be 3 to 100 characters');
    if (year === 'invalid') problems.push('year level must be 1 to 6');
    if (activeRaw && !TRUE_WORDS.has(activeRaw) && !FALSE_WORDS.has(activeRaw)) problems.push('active must be yes or no');
    const firstLine = seen.get(studentId);
    if (firstLine !== undefined && STUDENT_ID.test(studentId)) problems.push(`student ID already on line ${firstLine}`);
    if (problems.length > 0) {
      errors.push({ line, message: problems.join('; ') });
      continue;
    }
    seen.set(studentId, line);
    const text = (f: keyof typeof rosterFields, max: number) => cell(f).slice(0, max) || undefined;
    rows.push({
      line,
      studentId,
      fullName,
      course: text('course', 40),
      yearLevel: year === 'invalid' ? undefined : year,
      college: text('college', 80),
      section: text('section', 40),
      active: !FALSE_WORDS.has(activeRaw),
    });
  }
  return { rows, errors };
}

const differs = (row: ImportRow, existing: RosterStudentDoc) =>
  row.fullName !== existing.fullName ||
  (row.course !== undefined && row.course !== existing.course) ||
  (row.yearLevel !== undefined && row.yearLevel !== existing.yearLevel) ||
  (row.college !== undefined && row.college !== existing.college) ||
  (row.section !== undefined && row.section !== existing.section) ||
  row.active !== existing.active;

/**
 * Imports a roster CSV: new student IDs are added, known ones updated (empty cells leave a
 * field as it was). Bad lines are reported and skipped; the rest still import. `dryRun`
 * reports what would happen without writing anything.
 */
export async function importRoster(
  deps: Deps,
  text: string,
  options: z.infer<typeof importOptionsSchema>,
  ctx: AdminContext,
): Promise<ImportReport> {
  const { rows, errors } = readRows(text);
  if (rows.length === 0 && errors.length === 0) throw badRequest('csv_empty', 'The file has no students in it.');

  const existing = new Map<string, RosterStudentDoc>();
  for (let i = 0; i < rows.length; i += 1000) {
    const ids = rows.slice(i, i + 1000).map((r) => r.studentId);
    for (const doc of await RosterStudent.find({ studentId: { $in: ids } }).lean()) existing.set(doc.studentId, doc);
  }
  const toCreate = rows.filter((r) => !existing.has(r.studentId));
  const toUpdate = rows.filter((r) => existing.has(r.studentId) && differs(r, existing.get(r.studentId)!));
  const fileIds = rows.map((r) => r.studentId);
  const missingFilter = { studentId: { $nin: fileIds }, active: true };
  const deactivated = options.deactivateMissing && rows.length > 0 ? await RosterStudent.countDocuments(missingFilter) : 0;

  const report: ImportReport = {
    dryRun: options.dryRun,
    rows: rows.length + errors.length,
    created: toCreate.length,
    updated: toUpdate.length,
    unchanged: rows.length - toCreate.length - toUpdate.length,
    deactivated,
    errors,
    rematched: 0,
  };
  if (options.dryRun) return report;

  const ops = [...toCreate, ...toUpdate].map((r) => {
    const set: Record<string, unknown> = { fullName: r.fullName, nameTokens: nameTokens(r.fullName), active: r.active };
    for (const key of ['course', 'yearLevel', 'college', 'section'] as const) if (r[key] !== undefined) set[key] = r[key];
    return { updateOne: { filter: { studentId: r.studentId }, update: { $set: set }, upsert: true } };
  });
  for (let i = 0; i < ops.length; i += 1000) await RosterStudent.bulkWrite(ops.slice(i, i + 1000), { ordered: false });
  if (deactivated > 0) await RosterStudent.updateMany(missingFilter, { $set: { active: false } });

  report.rematched = await rematchPending(deps);
  await recordAudit({
    actor: ctx.adminId,
    actorRoles: ['admin'],
    action: 'roster.imported',
    details: { rows: report.rows, created: report.created, updated: report.updated, deactivated, errors: errors.length },
    ...ctx.meta,
  });
  return report;
}
