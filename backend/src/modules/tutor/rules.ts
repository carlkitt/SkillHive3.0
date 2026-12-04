import { z } from 'zod';
import { badRequest } from '../../lib/errors.js';
import { MAX_SEATS_PER_SLOT, type SeatTier } from '../../config/env.js';
import type { SlotMode } from '../../models/slot.js';

/**
 * Limits on what tutors can publish. Fixed product rules live here. Seats per slot grow with the
 * tutor's level (SLOT_SEATS_BY_LEVEL), and an online slot is also capped by how many people one
 * video call holds (VIDEO_CALL_MAX_PEOPLE), so both can change without a code change.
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

export interface ModeSeatLimit {
  maxSeats: number;
  /** The next level that raises this, so the app can say "Reach level 3 to open 5 seats"; null if none does. */
  next: { level: number; maxSeats: number } | null;
}

export interface SeatLimit {
  level: number;
  /** People one video call may hold, the tutor included. */
  videoCallMaxPeople: number;
  /** Learners per online slot: the level's seats, but never more than the call holds besides the tutor. */
  online: ModeSeatLimit;
  /** Learners per face-to-face slot: the level's seats. */
  faceToFace: ModeSeatLimit;
}

/** How many learners a tutor at `level` may take per slot, online and face to face. */
export function seatLimitFor(tiers: readonly SeatTier[], level: number, videoCallMaxPeople: number): SeatLimit {
  const current = [...tiers].reverse().find((t) => level >= t.fromLevel) ?? tiers[0]!;
  const forMode = (cap: number): ModeSeatLimit => {
    const seats = (t: SeatTier) => Math.min(t.maxSeats, cap);
    const next = tiers.find((t) => t.fromLevel > level && seats(t) > seats(current));
    return { maxSeats: seats(current), next: next ? { level: next.fromLevel, maxSeats: seats(next) } : null };
  };
  return {
    level,
    videoCallMaxPeople,
    online: forMode(videoCallMaxPeople - 1),
    faceToFace: forMode(MAX_SEATS_PER_SLOT),
  };
}

/** Throws unless a `mode` slot with `capacity` seats fits the limit. `index` names the slot in a batch. */
export function assertSeatsAllowed(limit: SeatLimit, mode: SlotMode, capacity: number, index?: number): void {
  const own = mode === 'online' ? limit.online : limit.faceToFace;
  if (capacity <= own.maxSeats) return;
  const at = index === undefined ? {} : { index };

  if (mode === 'online' && limit.faceToFace.maxSeats > limit.online.maxSeats) {
    // The call is full, not the tutor's level: a face-to-face class could take more.
    throw badRequest(
      'seats_above_video_call_limit',
      `A video call holds up to ${limit.videoCallMaxPeople} people including you, so an online slot can have up to ` +
        `${own.maxSeats} learners. A face-to-face class can have up to ${limit.faceToFace.maxSeats} at your level.`,
      { mode, maxSeats: own.maxSeats, videoCallMaxPeople: limit.videoCallMaxPeople, faceToFaceMaxSeats: limit.faceToFace.maxSeats, ...at },
    );
  }
  const kind = mode === 'online' ? 'online' : 'face-to-face';
  const more = own.next ? ` Reach level ${own.next.level} to open up to ${own.next.maxSeats}.` : '';
  throw badRequest(
    'seats_above_level_limit',
    `At level ${limit.level} you can open up to ${own.maxSeats} seats per ${kind} slot.${more}`,
    { mode, level: limit.level, maxSeats: own.maxSeats, next: own.next, ...at },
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
