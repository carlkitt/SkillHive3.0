import { defineConfig } from 'vitest/config';

export default defineConfig({
  test: {
    include: ['test/**/*.test.ts'],
    environment: 'node',
    testTimeout: 30_000,
    // The first run downloads a MongoDB binary for the in-memory replica set.
    hookTimeout: 600_000,
  },
});
