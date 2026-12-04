/** For a MongoDB duplicate-key error (code 11000), the first field of the violated index; otherwise null. */
export function duplicateKeyField(err: unknown): string | null {
  if (typeof err !== 'object' || err === null || (err as { code?: unknown }).code !== 11000) return null;
  const pattern = (err as { keyPattern?: Record<string, unknown> }).keyPattern;
  return (pattern && Object.keys(pattern)[0]) ?? 'unknown';
}
