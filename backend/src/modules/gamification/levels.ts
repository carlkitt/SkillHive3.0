/**
 * Levels come from total XP (LEVEL_XP thresholds). A level never goes down: an account whose
 * stored level is above what its XP gives (imported from v1) keeps it.
 */

/** The level `xp` reaches: how many thresholds it has passed (at least 1). */
export function levelFor(xp: number, thresholds: readonly number[]): number {
  let level = 1;
  for (let i = 1; i < thresholds.length; i++) if (xp >= thresholds[i]!) level = i + 1;
  return level;
}

export interface LevelProgress {
  level: number;
  xp: number;
  /** XP where the current level started. */
  levelXp: number;
  /** XP the next level needs; null at the top level. */
  nextLevelXp: number | null;
  maxLevel: number;
}

/** "Level 3, 340 / 600 XP": what the profile's progress bar shows. */
export function levelProgress(xp: number, storedLevel: number, thresholds: readonly number[]): LevelProgress {
  const level = Math.max(storedLevel, levelFor(xp, thresholds));
  return {
    level,
    xp,
    levelXp: thresholds[Math.min(level, thresholds.length) - 1]!,
    nextLevelXp: thresholds[level] ?? null,
    maxLevel: thresholds.length,
  };
}
