import { loadConfig, type Config } from '../../src/config/env.js';

export const baseTestEnv = {
  NODE_ENV: 'test',
  MONGODB_URI: 'mongodb://127.0.0.1:27017/skillhive_test',
  JWT_ACCESS_SECRET: 'test-secret-test-secret-test-secret!!',
} as const;

export function testConfig(overrides: Record<string, string> = {}): Config {
  return loadConfig({ ...baseTestEnv, ...overrides });
}
