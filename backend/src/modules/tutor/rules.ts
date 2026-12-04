import { z } from 'zod';

/** Limits on what tutors can publish. Product rules rather than money settings, so they live in code. */
export const RULES = {
  maxPriceHoney: 10_000,
  slot: {
    minMinutes: 15,
    maxMinutes: 240,
    maxDaysAhead: 90,
    maxCapacity: 50,
    maxPerRequest: 20,
  },
} as const;

/** Skills as tags: 1 to 10, each 2 to 40 characters, duplicates (ignoring case) dropped. */
export const skillsSchema = z
  .array(z.string().trim().min(2, 'Each skill needs at least 2 characters.').max(40))
  .min(1, 'Add at least one skill.')
  .max(10, 'Add at most 10 skills.')
  .transform((skills) => {
    const seen = new Set<string>();
    return skills.filter((s) => {
      const key = s.toLowerCase();
      if (seen.has(key)) return false;
      seen.add(key);
      return true;
    });
  });
