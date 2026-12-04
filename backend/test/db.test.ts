import { MongoMemoryServer } from 'mongodb-memory-server';
import mongoose, { Schema } from 'mongoose';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { assertReplicaSet, connectDatabase, disconnectDatabase, withTransaction } from '../src/db/connect.js';
import { startTestReplSet } from './helpers/mongo.js';

// A throwaway model, only to prove transactions behave on this machine's MongoDB build.
const Jar = mongoose.model('TestJar', new Schema({ name: String, honey: { type: Number, min: 0 } }));

let stop: () => Promise<boolean>;

beforeAll(async () => {
  const replSet = await startTestReplSet();
  stop = replSet.stop;
  await connectDatabase(replSet.uri);
  await Jar.createCollection();
});

afterAll(async () => {
  await disconnectDatabase();
  await stop();
});

describe('MongoDB replica set + transactions', () => {
  it('commits every write together', async () => {
    const result = await withTransaction(async (session) => {
      await Jar.create([{ name: 'a', honey: 95 }], { session });
      await Jar.create([{ name: 'b', honey: 190 }], { session });
      return 'done';
    });
    expect(result).toBe('done');
    expect(await Jar.countDocuments({ name: { $in: ['a', 'b'] } })).toBe(2);
  });

  it('rolls back every write when one step fails', async () => {
    await Jar.create({ name: 'learner', honey: 285 });

    await expect(
      withTransaction(async (session) => {
        await Jar.updateOne({ name: 'learner' }, { $inc: { honey: -85 } }, { session });
        throw new Error('seat already taken');
      }),
    ).rejects.toThrow('seat already taken');

    const learner = await Jar.findOne({ name: 'learner' }).lean();
    expect(learner?.honey).toBe(285);
  });

  it('accepts the replica set and refuses a standalone server', async () => {
    await expect(assertReplicaSet(mongoose.connection)).resolves.toBeTruthy();

    const standalone = await MongoMemoryServer.create();
    const other = await mongoose.createConnection(standalone.getUri()).asPromise();
    try {
      await expect(assertReplicaSet(other)).rejects.toThrow(/not running as a replica set/);
    } finally {
      await other.close();
      await standalone.stop();
    }
  });
});
