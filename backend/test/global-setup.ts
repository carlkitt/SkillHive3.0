import { MongoMemoryReplSet } from 'mongodb-memory-server';
import type { TestProject } from 'vitest/node';

declare module 'vitest' {
  export interface ProvidedContext {
    /** Connection string of the shared test replica set, with "__DB__" where the database name goes. */
    mongoUriTemplate: string;
  }
}

/**
 * One real single-node MongoDB replica set (the same shape as production) for the whole run;
 * each test file gets its own database in it (test/helpers/mongo.ts).
 */
export default async function setup(project: TestProject) {
  const replSet = await MongoMemoryReplSet.create({ replSet: { count: 1, storageEngine: 'wiredTiger' } });
  project.provide('mongoUriTemplate', replSet.getUri('__DB__'));
  return async () => {
    await replSet.stop();
  };
}
