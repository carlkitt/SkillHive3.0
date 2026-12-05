/** Lower-case, accents removed ("Peña" → "pena"), punctuation dropped, single spaces. */
export function normalizeName(value: string): string {
  return value
    .normalize('NFD')
    .replace(/\p{M}/gu, '')
    .toLowerCase()
    .replace(/[^\p{L}\p{N} ]/gu, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

/**
 * For search: like normalizeName, but keeps "+" and "#" so "C++" and "C#" stay searchable.
 * "Programación en C++!" → "programacion en c++".
 */
export function normalizeSearchText(value: string): string {
  return value
    .normalize('NFD')
    .replace(/\p{M}/gu, '')
    .toLowerCase()
    .replace(/[^\p{L}\p{N}+# ]/gu, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

/** The words of a search query (at most 6), normalised; every one must match. */
export function searchTokens(query: string): string[] {
  return [...new Set(normalizeSearchText(query).split(' ').filter(Boolean))].slice(0, 6);
}

export function nameTokens(value: string): string[] {
  return [...new Set(normalizeName(value).split(' ').filter((t) => t.length > 1))];
}

/** A URL-safe slug from a name: "Creative & Design" → "creative-design". */
export function toSlug(name: string, fallback = 'category'): string {
  return normalizeName(name).replace(/\s+/g, '-').slice(0, 60) || fallback;
}

/** Student IDs are stored upper-case without spaces or dashes ("2024-00008" = "202400008"). */
export function normalizeStudentId(value: string): string {
  return value.toUpperCase().replace(/[\s-]/g, '');
}

/** Course and college codes compare without case or spaces ("BS IT" = "bsit"). */
export function normalizeCode(value: string | null | undefined): string {
  return (value ?? '').toUpperCase().replace(/\s+/g, '');
}

export function levenshtein(a: string, b: string): number {
  if (a === b) return 0;
  if (a.length === 0) return b.length;
  if (b.length === 0) return a.length;
  let prev = Array.from({ length: b.length + 1 }, (_, i) => i);
  for (let i = 1; i <= a.length; i++) {
    const curr = [i];
    for (let j = 1; j <= b.length; j++) {
      const cost = a[i - 1] === b[j - 1] ? 0 : 1;
      curr[j] = Math.min(prev[j]! + 1, curr[j - 1]! + 1, prev[j - 1]! + cost);
    }
    prev = curr;
  }
  return prev[b.length]!;
}

/**
 * Name similarity 0–100, ported from v1's compare_registrations.php:
 * 70% Levenshtein similarity + 30% token overlap (10 per shared word, capped at 30).
 */
export function nameSimilarity(a: string, b: string): number {
  const an = normalizeName(a);
  const bn = normalizeName(b);
  if (!an || !bn) return 0;
  if (an === bn) return 100;
  const maxLen = Math.max(an.length, bn.length);
  const levScore = Math.max(0, 100 - Math.trunc((levenshtein(an, bn) / maxLen) * 100));
  const bTokens = new Set(bn.split(' '));
  const overlap = an.split(' ').filter((t) => bTokens.has(t)).length;
  const tokenScore = Math.min(30, overlap * 10);
  return Math.max(0, Math.min(100, Math.round(levScore * 0.7 + tokenScore * 0.3)));
}

export function escapeRegex(value: string): string {
  return value.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

export function initialsOf(fullName: string): string {
  const parts = fullName.trim().split(/\s+/).filter(Boolean);
  if (parts.length === 0) return '?';
  const first = parts[0]![0] ?? '';
  const last = parts.length > 1 ? (parts[parts.length - 1]![0] ?? '') : '';
  return (first + last).toUpperCase();
}
