import type { Types } from 'mongoose';
import { nameSimilarity, nameTokens, normalizeCode } from '../../lib/text.js';
import { RosterStudent } from '../../models/roster-student.js';

/**
 * How well a sign-up matches a roster entry, 0–100. Weights from v1 compare_registrations.php:
 *   student ID equal +50 · name similarity × 30 · course +10 · year +5 · college +5
 * Without a student-ID match the score is capped at 50, so a "strong match" (≥ 85 by default,
 * eligible for bulk approval) always means the ID matched. Inactive roster entries cap at 60.
 */

export interface MatchInput {
  studentId: string;
  fullName: string;
  course?: string | null | undefined;
  yearLevel?: number | null | undefined;
  college?: string | null | undefined;
}

export interface RosterEntry extends MatchInput {
  _id: Types.ObjectId;
  active: boolean;
}

export interface RosterMatch {
  roster: Types.ObjectId;
  score: number;
  reasons: string[];
}

export const NO_ID_MATCH_CAP = 50;
export const INACTIVE_CAP = 60;
const MIN_SCORE_TO_LIST = 20;
const MAX_MATCHES = 5;

export function scoreRosterMatch(input: MatchInput, roster: RosterEntry): RosterMatch {
  const reasons: string[] = [];
  let score = 0;

  const idMatch = input.studentId === roster.studentId;
  if (idMatch) {
    score += 50;
    reasons.push('student_id');
  }
  const similarity = nameSimilarity(input.fullName, roster.fullName);
  score += Math.round((30 * similarity) / 100);
  reasons.push(`name:${similarity}`);

  if (input.course && roster.course && normalizeCode(input.course) === normalizeCode(roster.course)) {
    score += 10;
    reasons.push('course');
  }
  if (input.yearLevel && input.yearLevel === roster.yearLevel) {
    score += 5;
    reasons.push('year');
  }
  if (input.college && roster.college && normalizeCode(input.college) === normalizeCode(roster.college)) {
    score += 5;
    reasons.push('college');
  }

  if (!idMatch) score = Math.min(score, NO_ID_MATCH_CAP);
  if (!roster.active) {
    score = Math.min(score, INACTIVE_CAP);
    reasons.push('inactive');
  }
  return { roster: roster._id, score, reasons };
}

/** The best roster candidates for a sign-up: same student ID, or sharing a word of the name. */
export async function findRosterMatches(input: MatchInput): Promise<{ matches: RosterMatch[]; bestScore: number }> {
  const tokens = nameTokens(input.fullName);
  const candidates = await RosterStudent.find({
    $or: [{ studentId: input.studentId }, ...(tokens.length ? [{ nameTokens: { $in: tokens } }] : [])],
  })
    .select({ studentId: 1, fullName: 1, course: 1, yearLevel: 1, college: 1, active: 1 })
    .limit(200)
    .lean();

  return rankRosterMatches(input, candidates);
}

/** Scores candidates and keeps the best few (also used by the v1 importer, on a roster held in memory). */
export function rankRosterMatches(input: MatchInput, candidates: RosterEntry[]): { matches: RosterMatch[]; bestScore: number } {
  const matches = candidates
    .map((c) => scoreRosterMatch(input, c))
    .filter((m) => m.score >= MIN_SCORE_TO_LIST)
    .sort((a, b) => b.score - a.score)
    .slice(0, MAX_MATCHES);
  return { matches, bestScore: matches[0]?.score ?? 0 };
}
