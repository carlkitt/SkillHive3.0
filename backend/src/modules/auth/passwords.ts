import bcrypt from 'bcryptjs';
import { z } from 'zod';
import { randomToken } from '../../lib/crypto.js';

export const hashPassword = (plain: string, rounds: number): Promise<string> => bcrypt.hash(plain, rounds);
export const verifyPassword = (plain: string, hash: string): Promise<boolean> => bcrypt.compare(plain, hash);

let dummyHash: Promise<string> | undefined;

/**
 * Spends the same time as a real check when the username doesn't exist, so response times
 * don't reveal which usernames are registered.
 */
export async function burnPasswordCheck(plain: string, rounds: number): Promise<void> {
  dummyHash ??= bcrypt.hash('skillhive-timing-equaliser', rounds);
  await bcrypt.compare(plain, await dummyHash);
}

export const usernameSchema = z
  .string()
  .trim()
  .toLowerCase()
  .regex(
    /^[a-z0-9][a-z0-9._]{1,28}[a-z0-9]$/,
    'Use 3 to 30 letters, numbers, dots or underscores, starting and ending with a letter or number.',
  );

/** bcrypt only reads the first 72 bytes, so longer passwords are refused rather than truncated. */
export const passwordSchema = z
  .string()
  .min(8, 'Use at least 8 characters.')
  .refine((v) => Buffer.byteLength(v, 'utf8') <= 72, 'Use at most 72 characters.')
  .refine((v) => /\p{L}/u.test(v) && /\p{N}/u.test(v), 'Use at least one letter and one number.');

/** A one-time password for a new or reset account (16 characters); the owner must change it at first login. */
export function temporaryPassword(): string {
  for (;;) {
    const candidate = randomToken(12);
    if (passwordSchema.safeParse(candidate).success) return candidate;
  }
}
