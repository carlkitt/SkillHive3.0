import { Types } from 'mongoose';
import { describe, expect, it } from 'vitest';
import { nameSimilarity, normalizeName, normalizeStudentId } from '../src/lib/text.js';
import { scoreRosterMatch, type RosterEntry } from '../src/modules/registrations/matching.js';

const roster = (overrides: Partial<RosterEntry> = {}): RosterEntry => ({
  _id: new Types.ObjectId(),
  studentId: '202400008',
  fullName: 'Maria Clara Dela Cruz',
  course: 'BSIT',
  yearLevel: 2,
  college: 'CCS',
  active: true,
  ...overrides,
});

describe('text helpers', () => {
  it('normalises student IDs so dashes and spaces never create a second account', () => {
    expect(normalizeStudentId('2024-00008')).toBe('202400008');
    expect(normalizeStudentId(' 2024 00008 ')).toBe('202400008');
    expect(normalizeStudentId('c-2024-008')).toBe('C2024008');
  });

  it('normalises names: case, accents and punctuation', () => {
    expect(normalizeName('  Peña,  JOSÉ  Jr. ')).toBe('pena jose jr');
  });

  it('scores name similarity like v1', () => {
    expect(nameSimilarity('Maria Clara Dela Cruz', 'maria clara dela cruz')).toBe(100);
    // One typo: 96 × 0.7 + 30 × 0.3 = 76, exactly as v1 scored it.
    expect(nameSimilarity('Maria Clara Dela Cruz', 'Maria Klara Dela Cruz')).toBe(76);
    expect(nameSimilarity('Maria Clara Dela Cruz', 'Juan Santos')).toBeLessThan(40);
    expect(nameSimilarity('', 'Juan')).toBe(0);
  });
});

describe('roster match score', () => {
  const signUp = { studentId: '202400008', fullName: 'Maria Clara Dela Cruz', course: 'BS IT', yearLevel: 2, college: 'ccs' };

  it('gives 100 when everything matches (course and college compared without case or spaces)', () => {
    const match = scoreRosterMatch(signUp, roster());
    expect(match.score).toBe(100);
    expect(match.reasons).toEqual(['student_id', 'name:100', 'course', 'year', 'college']);
  });

  it('caps a match without the student ID at 50, so it can never be a strong match', () => {
    const match = scoreRosterMatch({ ...signUp, studentId: '202499999' }, roster());
    expect(match.score).toBe(50);
    expect(match.reasons).not.toContain('student_id');
  });

  it('caps an inactive roster entry at 60', () => {
    const match = scoreRosterMatch(signUp, roster({ active: false }));
    expect(match.score).toBe(60);
    expect(match.reasons).toContain('inactive');
  });

  it('needs more than the ID and name to reach the strong-match line (85)', () => {
    const idAndName = scoreRosterMatch({ studentId: '202400008', fullName: 'Maria Clara Dela Cruz' }, roster());
    expect(idAndName.score).toBe(80);
    const plusCourse = scoreRosterMatch({ ...signUp, yearLevel: 3, college: 'CBA' }, roster());
    expect(plusCourse.score).toBe(90);
  });

  it('scores a matching ID with a different name low enough for a human to look', () => {
    const match = scoreRosterMatch({ ...signUp, fullName: 'Juan Santos' }, roster());
    expect(match.score).toBeLessThan(85);
  });
});
