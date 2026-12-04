import { MongoMemoryReplSet } from 'mongodb-memory-server';

/**
 * Starts a real single-node MongoDB replica set (the same shape as production), so tests
 * exercise transactions exactly as the server PC will.
 */
export async function startTestReplSet(dbName = 'skillhive_test') {
  const replSet = await MongoMemoryReplSet.create({ replSet: { count: 1, storageEngine: 'wiredTiger' } });
  return {
    uri: replSet.getUri(dbName),
    stop: () => replSet.stop(),
  };
}
