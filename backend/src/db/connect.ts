import mongoose, { type ClientSession, type Connection } from 'mongoose';
import type { Logger } from '../lib/logger.js';

/**
 * Connects Mongoose and refuses to run against a standalone server: every money operation
 * (top-ups, bookings, refunds, cash-outs) needs multi-document transactions, which MongoDB
 * only offers on a replica set. A single-node replica set is enough (docs/BUILD_PLAN.md §3).
 */
export async function connectDatabase(uri: string, logger?: Logger): Promise<typeof mongoose> {
  mongoose.set('strictQuery', true);
  await mongoose.connect(uri, { serverSelectionTimeoutMS: 10_000 });

  try {
    const replicaSet = await assertReplicaSet(mongoose.connection);
    logger?.info({ replicaSet, db: mongoose.connection.name }, 'connected to MongoDB');
  } catch (err) {
    await mongoose.disconnect();
    throw err;
  }
  return mongoose;
}

/** Returns the replica set name, or throws if the server is standalone. */
export async function assertReplicaSet(connection: Connection): Promise<string> {
  const db = connection.db;
  if (!db) throw new Error('MongoDB connection has no database handle.');
  const hello = (await db.admin().command({ hello: 1 })) as { setName?: string };
  if (!hello.setName) {
    throw new Error(
      'MongoDB is not running as a replica set, so transactions are unavailable. ' +
        'Set replication.replSetName in mongod.cfg, restart MongoDB and run rs.initiate().',
    );
  }
  return hello.setName;
}

export async function disconnectDatabase(): Promise<void> {
  await mongoose.disconnect();
}

/**
 * Runs `fn` in a transaction, retrying on transient errors, and returns its result.
 * Pass `session` to every read and write inside `fn`.
 */
export async function withTransaction<T>(fn: (session: ClientSession) => Promise<T>): Promise<T> {
  const session = await mongoose.startSession();
  try {
    let result!: T;
    await session.withTransaction(async () => {
      result = await fn(session);
    });
    return result;
  } finally {
    await session.endSession();
  }
}
