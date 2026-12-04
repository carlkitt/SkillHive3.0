import { defineConfig } from 'vitest/config';

export default defineConfig({
  test: {
    include: ['test/**/*.test.ts'],
    environment: 'node',
    // One shared MongoDB replica set; each test file uses its own database.
    globalSetup: ['test/global-setup.ts'],
    testTimeout: 30_000,
    // The first run downloads a MongoDB binary for the in-memory replica set.
    hookTimeout: 600_000,
  },
});
