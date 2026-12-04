import type { Express } from 'express';
import sharp from 'sharp';
import request from 'supertest';
import { expect } from 'vitest';
import type { Deps } from '../../src/deps.js';
import { nameTokens } from '../../src/lib/text.js';
import { Category } from '../../src/models/category.js';
import type { Role } from '../../src/models/common.js';
import { RosterStudent } from '../../src/models/roster-student.js';
import { User } from '../../src/models/user.js';
import { hashPassword } from '../../src/modules/auth/passwords.js';

export const DEFAULT_PASSWORD = 'honeybee123';

let counter = 0;

export interface TestUserOptions {
  username?: string;
  password?: string;
  fullName?: string;
  studentId?: string;
  roles?: Role[];
  status?: 'active' | 'deactivated';
  mustChangePassword?: boolean;
  email?: string;
  /** Extra fields stored as-is, e.g. { tutorProfile: { ratingAvg: 4.8 } }. */
  extra?: Record<string, unknown>;
}

/** Inserts an account directly (as an approved sign-up or create-admin would). */
export async function createTestUser(deps: Deps, options: TestUserOptions = {}) {
  // Taken before any await, so users created in parallel get different numbers.
  const n = ++counter;
  const password = options.password ?? DEFAULT_PASSWORD;
  const [user] = await User.create([
    {
      username: options.username ?? `bee${n}`,
      passwordHash: await hashPassword(password, deps.config.auth.bcryptRounds),
      fullName: options.fullName ?? `Test Bee ${n}`,
      studentId: options.studentId ?? `2024${String(n).padStart(5, '0')}`,
      roles: options.roles ?? ['learner'],
      status: options.status ?? 'active',
      mustChangePassword: options.mustChangePassword ?? false,
      email: options.email,
      college: 'CCS',
      course: 'BSIT',
      yearLevel: 2,
      ...options.extra,
    },
  ]);
  return { user: user!, id: String(user!._id), username: user!.username, password };
}

export interface LoginBody {
  accessToken: string;
  refreshToken: string;
  accessTokenExpiresAt: string;
  refreshTokenExpiresAt: string;
  user: { id: string; username: string; mustChangePassword: boolean; roles: string[] };
}

export async function loginAs(app: Express, username: string, password = DEFAULT_PASSWORD): Promise<LoginBody> {
  const res = await request(app).post('/api/v1/auth/login').send({ username, password });
  expect(res.status, JSON.stringify(res.body)).toBe(200);
  return res.body as LoginBody;
}

export const bearer = (token: string) => `Bearer ${token}`;

export async function seedRoster(
  entries: { studentId: string; fullName: string; course?: string; yearLevel?: number; college?: string; active?: boolean }[],
) {
  return RosterStudent.insertMany(entries.map((e) => ({ ...e, nameTokens: nameTokens(e.fullName) })));
}

/** A small real image, optionally with EXIF data (to prove it gets stripped). */
export async function testImage(format: 'png' | 'jpeg' = 'png', withExif = false): Promise<Buffer> {
  let image = sharp({ create: { width: 64, height: 48, channels: 3, background: '#F7A21B' } });
  if (withExif) image = image.withExif({ IFD0: { Copyright: 'secret-location-marker' } });
  return format === 'png' ? image.png().toBuffer() : image.jpeg().toBuffer();
}

/** Shape of every error response. */
export interface ErrorBody {
  error: { code: string; message: string; details?: unknown };
}

/** A tutor (Forager Bee): learner + tutor roles. */
export function createTestTutor(deps: Deps, options: TestUserOptions = {}) {
  return createTestUser(deps, { roles: ['learner', 'tutor'], ...options });
}

let categoryCounter = 0;

export async function createTestCategory(overrides: { name?: string; slug?: string; active?: boolean; sortOrder?: number } = {}) {
  categoryCounter += 1;
  const name = overrides.name ?? `Category ${categoryCounter}`;
  const [category] = await Category.create([
    { name, slug: overrides.slug ?? name.toLowerCase().replace(/[^a-z0-9]+/g, '-'), sortOrder: categoryCounter, ...overrides },
  ]);
  return category!;
}

/** A time `days` days after `now`, at hour:minute UTC; always in the future for days >= 1. */
export function daysFromNow(now: Date, days: number, hour: number, minute = 0): Date {
  const d = new Date(now);
  d.setUTCDate(d.getUTCDate() + days);
  d.setUTCHours(hour, minute, 0, 0);
  return d;
}
