import { loadConfig, type Config } from '../../src/config/env.js';

export const baseTestEnv = {
  NODE_ENV: 'test',
  MONGODB_URI: 'mongodb://127.0.0.1:27017/skillhive_test',
  JWT_ACCESS_SECRET: 'test-secret-test-secret-test-secret!!',
  // Fast hashing; limits high enough that only the rate-limit tests hit them.
  BCRYPT_ROUNDS: '4',
  RATE_LIMIT_LOGIN_PER_15_MIN: '10000',
  RATE_LIMIT_AUTH_PER_15_MIN: '10000',
  RATE_LIMIT_API_PER_MIN: '100000',
  RATE_LIMIT_SOCIAL_PER_MIN: '100000',
} as const;

export function testConfig(overrides: Record<string, string> = {}): Config {
  return loadConfig({ ...baseTestEnv, ...overrides });
}
