import type { Types } from 'mongoose';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { toCsv } from '../../lib/csv.js';
import { notFound } from '../../lib/errors.js';
import { Booking } from '../../models/booking.js';
import { Cashout } from '../../models/cashout.js';
import { HoneyTransaction } from '../../models/honey-transaction.js';
import { Payment } from '../../models/payment.js';
import { TutoringSession } from '../../models/tutoring-session.js';
import { User } from '../../models/user.js';
import { recordAudit } from '../audit/audit.service.js';
import { formatPesos } from '../wallet/cashouts.service.js';
import { localDate, localParts } from '../wallet/money.js';
import { getAnalytics, honeyInCirculation } from './analytics.service.js';
import type { AdminContext } from './context.js';
import { renderTablePdf } from './pdf.js';
import { dateRangeSchema, resolveRange, type DateRange } from './range.js';

/**
 * Reports for the admin app's Reports page: `GET /admin/reports/:kind?format=csv|pdf&from&to`.
 * CSV opens in Excel (UTF-8 with BOM); PDF is a printable table. Every export is audited,
 * since the files carry students' names and GCash numbers.
 */

export const REPORT_KINDS = ['summary', 'topups', 'cashouts', 'bookings', 'honey-ledger', 'users'] as const;
export type ReportKind = (typeof REPORT_KINDS)[number];

export const reportQuerySchema = dateRangeSchema.extend({ format: z.enum(['csv', 'pdf']).default('csv') });

/** A PDF is for reading and printing; the CSV carries everything (up to its own limit). */
const MAX_ROWS = { csv: 20_000, pdf: 2_000 } as const;

type Cell = string | number | null | undefined;

interface Column {
  label: string;
  weight: number;
  align?: 'left' | 'right';
}

interface Report {
  title: string;
  columns: Column[];
  rows: Cell[][];
  totals?: Cell[];
  truncated: boolean;
}

const money = (centavos: number) => formatPesos(centavos / 100);

function stamp(at: Date | null | undefined, tz: string): string {
  if (!at) return '';
  return `${localDate(at, tz)} ${localParts(at, tz).time}`;
}

async function namesById(ids: Types.ObjectId[]): Promise<Map<string, { username: string; fullName: string }>> {
  const rows = await User.find({ _id: { $in: ids } }).select({ username: 1, fullName: 1 }).lean();
  return new Map(rows.map((u) => [String(u._id), { username: u.username, fullName: u.fullName }]));
}

const created = (range: DateRange, field = 'createdAt') => ({ [field]: { $gte: range.start, $lt: range.end } });

async function topupsReport(deps: Deps, range: DateRange, max: number): Promise<Report> {
  const rows = await Payment.find(created(range)).sort({ createdAt: 1, _id: 1 }).limit(max + 1).lean();
  const shown = rows.slice(0, max);
  const people = await namesById(shown.map((p) => p.user));
  const added = shown.filter((p) => p.status === 'honey_added');
  return {
    title: 'GCash top-ups',
    columns: [
      { label: 'Started', weight: 1.3 },
      { label: 'Reference', weight: 1.6 },
      { label: 'Student', weight: 2 },
      { label: 'Username', weight: 1.3 },
      { label: 'Pesos', weight: 0.9, align: 'right' },
      { label: 'Honey', weight: 0.8, align: 'right' },
      { label: 'Status', weight: 1.1 },
      { label: 'Honey added', weight: 1.3 },
    ],
    rows: shown.map((p) => [
      stamp(p.createdAt, deps.config.timezone),
      p.reference,
      people.get(String(p.user))?.fullName ?? 'Deleted account',
      people.get(String(p.user))?.username ?? '',
      money(p.pesoCentavos),
      p.honey,
      p.status,
      stamp(p.honeyAddedAt, deps.config.timezone),
    ]),
    totals: [
      `${added.length} paid of ${shown.length}`,
      '',
      '',
      '',
      money(added.reduce((s, p) => s + p.pesoCentavos, 0)),
      added.reduce((s, p) => s + p.honey, 0),
      '',
      '',
    ],
    truncated: rows.length > max,
  };
}

async function cashoutsReport(deps: Deps, range: DateRange, max: number): Promise<Report> {
  const rows = await Cashout.find(created(range)).sort({ createdAt: 1, _id: 1 }).limit(max + 1).lean();
  const shown = rows.slice(0, max);
  const people = await namesById(shown.map((c) => c.tutor));
  const paid = shown.filter((c) => c.status === 'paid');
  return {
    title: 'Cash-outs',
    columns: [
      { label: 'Requested', weight: 1.3 },
      { label: 'Payout date', weight: 1 },
      { label: 'Tutor', weight: 1.8 },
      { label: 'GCash number', weight: 1.2 },
      { label: 'GCash name', weight: 1.6 },
      { label: 'Honey', weight: 0.8, align: 'right' },
      { label: 'Pesos', weight: 0.9, align: 'right' },
      { label: 'Status', weight: 0.9 },
      { label: 'GCash reference', weight: 1.4 },
      { label: 'Paid', weight: 1.3 },
    ],
    rows: shown.map((c) => [
      stamp(c.createdAt, deps.config.timezone),
      c.payoutDate,
      people.get(String(c.tutor))?.fullName ?? 'Deleted account',
      c.gcash?.number,
      c.gcash?.name,
      c.honey,
      money(c.pesoCentavos),
      c.status,
      c.gcashReference ?? (c.status === 'rejected' ? `Rejected: ${c.rejectReason ?? ''}` : ''),
      stamp(c.paidAt, deps.config.timezone),
    ]),
    totals: [
      `${paid.length} paid of ${shown.length}`,
      '',
      '',
      '',
      '',
      paid.reduce((s, c) => s + c.honey, 0),
      money(paid.reduce((s, c) => s + c.pesoCentavos, 0)),
      '',
      '',
      '',
    ],
    truncated: rows.length > max,
  };
}

async function bookingsReport(deps: Deps, range: DateRange, max: number): Promise<Report> {
  const rows = await Booking.find(created(range)).sort({ createdAt: 1, _id: 1 }).limit(max + 1).lean();
  const shown = rows.slice(0, max);
  const [people, sessions] = await Promise.all([
    namesById(shown.flatMap((b) => [b.learner, b.tutor])),
    TutoringSession.find({ _id: { $in: shown.map((b) => b.session) } }).select({ title: 1 }).lean(),
  ]);
  const titles = new Map(sessions.map((s) => [String(s._id), s.title]));
  const tz = deps.config.timezone;
  return {
    title: 'Bookings',
    columns: [
      { label: 'Booked', weight: 1.3 },
      { label: 'Learner', weight: 1.7 },
      { label: 'Tutor', weight: 1.7 },
      { label: 'Session', weight: 2.2 },
      { label: 'Starts', weight: 1.3 },
      { label: 'Status', weight: 0.9 },
      { label: 'Price', weight: 0.7, align: 'right' },
      { label: 'Voucher', weight: 0.7, align: 'right' },
      { label: 'Paid', weight: 0.7, align: 'right' },
      { label: 'Honey is', weight: 0.9 },
    ],
    rows: shown.map((b) => [
      stamp(b.createdAt, tz),
      people.get(String(b.learner))?.fullName ?? 'Deleted account',
      people.get(String(b.tutor))?.fullName ?? 'Deleted account',
      titles.get(String(b.session)) ?? 'Removed session',
      stamp(b.startsAt, tz),
      b.status,
      b.priceHoney,
      b.discountHoney,
      b.paidHoney,
      b.escrow,
    ]),
    totals: [
      `${shown.length} bookings`,
      '',
      '',
      '',
      '',
      '',
      shown.reduce((s, b) => s + b.priceHoney, 0),
      shown.reduce((s, b) => s + b.discountHoney, 0),
      shown.reduce((s, b) => s + b.paidHoney, 0),
      '',
    ],
    truncated: rows.length > max,
  };
}

async function ledgerReport(deps: Deps, range: DateRange, max: number): Promise<Report> {
  const rows = await HoneyTransaction.find(created(range)).sort({ createdAt: 1, _id: 1 }).limit(max + 1).lean();
  const shown = rows.slice(0, max);
  const people = await namesById(shown.map((t) => t.user));
  return {
    title: 'Honey ledger',
    columns: [
      { label: 'When', weight: 1.3 },
      { label: 'User', weight: 1.8 },
      { label: 'Type', weight: 1.3 },
      { label: 'Amount', weight: 0.8, align: 'right' },
      { label: 'Balance after', weight: 0.9, align: 'right' },
      { label: 'Cashable change', weight: 1, align: 'right' },
      { label: 'Held change', weight: 0.9, align: 'right' },
      { label: 'Note', weight: 3 },
    ],
    rows: shown.map((t) => [
      stamp(t.createdAt, deps.config.timezone),
      people.get(String(t.user))?.fullName ?? 'Deleted account',
      t.type,
      t.amount,
      t.balanceAfter,
      t.cashableDelta ?? 0,
      t.heldDelta ?? 0,
      t.note,
    ]),
    totals: [`${shown.length} lines`, '', '', shown.reduce((s, t) => s + t.amount, 0), '', '', '', ''],
    truncated: rows.length > max,
  };
}

async function usersReport(deps: Deps, range: DateRange, max: number): Promise<Report> {
  const rows = await User.find({ roles: { $in: ['learner', 'tutor'] }, ...created(range) })
    .sort({ createdAt: 1, _id: 1 })
    .limit(max + 1)
    .lean();
  const shown = rows.slice(0, max);
  return {
    title: 'New users',
    columns: [
      { label: 'Joined', weight: 1.3 },
      { label: 'Username', weight: 1.3 },
      { label: 'Name', weight: 2 },
      { label: 'Student ID', weight: 1.1 },
      { label: 'College', weight: 0.9 },
      { label: 'Course', weight: 0.9 },
      { label: 'Year', weight: 0.5, align: 'right' },
      { label: 'Bee', weight: 0.9 },
      { label: 'Status', weight: 0.9 },
      { label: 'Level', weight: 0.5, align: 'right' },
      { label: 'Honey', weight: 0.7, align: 'right' },
    ],
    rows: shown.map((u) => [
      stamp(u.createdAt, deps.config.timezone),
      u.username,
      u.fullName,
      u.studentId,
      u.college,
      u.course,
      u.yearLevel,
      u.roles.includes('tutor') ? 'Forager' : 'Apprentice',
      u.status,
      u.level,
      u.wallet?.balance ?? 0,
    ]),
    totals: [`${shown.length} users`, '', '', '', '', '', '', '', '', '', ''],
    truncated: rows.length > max,
  };
}

async function summaryReport(deps: Deps, range: DateRange): Promise<Report> {
  const [{ totals }, circulation, pending] = await Promise.all([
    getAnalytics(deps, { from: range.from, to: range.to }),
    honeyInCirculation(),
    Cashout.aggregate<{ count: number; honey: number; centavos: number }>([
      { $match: { status: 'requested' } },
      { $group: { _id: null, count: { $sum: 1 }, honey: { $sum: '$honey' }, centavos: { $sum: '$pesoCentavos' } } },
    ]),
  ]);
  const p = pending[0];
  const rows: Cell[][] = [
    ['New users', totals.newUsers],
    ['Bookings made', totals.bookings],
    ['Honey paid for bookings', totals.bookingHoney],
    ['Sessions completed', totals.completedSessions],
    ['Honey earned by tutors (completed sessions)', totals.tutorEarnings],
    ['Honey SkillHive paid for vouchers', totals.voucherHoney],
    ['GCash top-ups', totals.topups],
    ['Pesos received from top-ups', `₱${formatPesos(totals.topupPesos)}`],
    ['Honey issued by top-ups', totals.honeyIssued],
    ['Cash-outs paid', totals.cashoutsPaid],
    ['Pesos paid to tutors', `₱${formatPesos(totals.cashoutPesos)}`],
    ['Cash-outs waiting now', `${p?.count ?? 0} (₱${money(p?.centavos ?? 0)}, ${p?.honey ?? 0} Honey)`],
    ['Honey in wallets now', circulation.balance],
    ['  of which earned (cashable)', circulation.cashable],
    ['Honey held for cash-outs now', circulation.held],
  ];
  return {
    title: 'Summary',
    columns: [
      { label: 'Measure', weight: 3 },
      { label: 'Value', weight: 2, align: 'right' },
    ],
    rows,
    truncated: false,
  };
}

export interface ReportFile {
  filename: string;
  contentType: string;
  body: Buffer | string;
  rows: number;
  truncated: boolean;
}

export async function buildReport(
  deps: Deps,
  kind: string,
  query: z.infer<typeof reportQuerySchema>,
  ctx: AdminContext,
): Promise<ReportFile> {
  if (!(REPORT_KINDS as readonly string[]).includes(kind)) throw notFound(`There is no "${kind}" report.`);
  const range = resolveRange(deps, query);
  const max = MAX_ROWS[query.format];
  const builders: Record<ReportKind, () => Promise<Report>> = {
    summary: () => summaryReport(deps, range),
    topups: () => topupsReport(deps, range, max),
    cashouts: () => cashoutsReport(deps, range, max),
    bookings: () => bookingsReport(deps, range, max),
    'honey-ledger': () => ledgerReport(deps, range, max),
    users: () => usersReport(deps, range, max),
  };
  const report = await builders[kind as ReportKind]();
  const base = `skillhive-${kind}-${range.from}-to-${range.to}`;
  const note = report.truncated ? `Only the first ${max} rows are included. Pick a shorter range${query.format === 'pdf' ? ' or download the CSV' : ''} for the rest.` : undefined;

  let file: ReportFile;
  if (query.format === 'csv') {
    const rows = report.totals ? [...report.rows, report.totals.map((c, i) => (i === 0 ? `Total: ${c ?? ''}` : c))] : report.rows;
    file = {
      filename: `${base}.csv`,
      contentType: 'text/csv; charset=utf-8',
      body: toCsv(report.columns.map((c) => c.label), note ? [...rows, [note]] : rows),
      rows: report.rows.length,
      truncated: report.truncated,
    };
  } else {
    const generated = stamp(deps.now(), deps.config.timezone);
    const text = (cells: Cell[]) => cells.map((c) => (c === null || c === undefined ? '' : String(c)));
    file = {
      filename: `${base}.pdf`,
      contentType: 'application/pdf',
      body: await renderTablePdf({
        title: `SkillHive · ${report.title}`,
        subtitle: `${range.from} to ${range.to} (${deps.config.timezone}) · generated ${generated} · ${report.rows.length} rows`,
        columns: report.columns,
        rows: report.rows.map(text),
        totals: report.totals ? text(report.totals) : undefined,
        note,
      }),
      rows: report.rows.length,
      truncated: report.truncated,
    };
  }
  await recordAudit({
    actor: ctx.adminId,
    actorRoles: ['admin'],
    action: 'report.exported',
    details: { kind, format: query.format, from: range.from, to: range.to, rows: file.rows, truncated: file.truncated },
    ...ctx.meta,
  });
  return file;
}
