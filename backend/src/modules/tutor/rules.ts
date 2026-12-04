import { z } from 'zod';
import { badRequest } from '../../lib/errors.js';
import { MAX_SEATS_PER_SLOT, type SeatTier } from '../../config/env.js';

/**
 * Limits on what tutors can publish. Fixed product rules live here; seats per slot grow with the
 * tutor's level and come from SLOT_SEATS_BY_LEVEL, so they can change without a code change.
 */
export const RULES = {
  maxPriceHoney: 10_000,
  slot: {
    minMinutes: 15,
    maxMinutes: 240,
    maxDaysAhead: 90,
    maxCapacity: MAX_SEATS_PER_SLOT,
    maxPerRequest: 20,
  },
} as const;

export interface SeatLimit {
  level: number;
  maxSeatsPerSlot: number;
  /** The next tier up, so the app can say "Reach level 3 to open 5 seats"; null at the top. */
  next: { level: number; maxSeatsPerSlot: number } | null;
}

/** How many seats a tutor at `level` may open per slot. */
export function seatLimitFor(tiers: readonly SeatTier[], level: number): SeatLimit {
  const current = [...tiers].reverse().find((t) => level >= t.fromLevel) ?? tiers[0]!;
  const next = tiers.find((t) => t.fromLevel > level && t.maxSeats > current.maxSeats);
  return {
    level,
    maxSeatsPerSlot: current.maxSeats,
    next: next ? { level: next.fromLevel, maxSeatsPerSlot: next.maxSeats } : null,
  };
}

export function seatLimitError(limit: SeatLimit, index?: number) {
  const more = limit.next ? ` Reach level ${limit.next.level} to open up to ${limit.next.maxSeatsPerSlot}.` : '';
  return badRequest(
    'seats_above_level_limit',
    `At level ${limit.level} you can open up to ${limit.maxSeatsPerSlot} seats per slot.${more}`,
    { ...limit, ...(index === undefined ? {} : { index }) },
  );
}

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
