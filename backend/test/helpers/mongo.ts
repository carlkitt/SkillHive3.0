import { randomUUID } from 'node:crypto';
import { inject } from 'vitest';

/** A connection string for a fresh, uniquely named database on the shared test replica set. */
export function testDatabaseUri(prefix = 'test'): string {
  const name = `${prefix}_${randomUUID().replaceAll('-', '').slice(0, 16)}`;
  return inject('mongoUriTemplate').replace('__DB__', name);
}
