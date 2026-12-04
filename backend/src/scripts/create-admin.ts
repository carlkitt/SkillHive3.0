/**
 * Creates an admin account, or resets one's password, and prints a one-time temporary password.
 * The admin must set their own password at first login.
 *
 *   npm run create-admin -- --username hiveadmin --name "Hive Admin"
 *   npm run create-admin -- --username hiveadmin --reset
 *
 * On the server PC (built code): node dist/scripts/create-admin.js --username ...
 */
import { existsSync } from 'node:fs';
import { parseArgs } from 'node:util';
import { loadConfig } from '../config/env.js';
import { connectDatabase, disconnectDatabase } from '../db/connect.js';
import { initModels } from '../db/models.js';
import { createDeps } from '../deps.js';
import { randomToken } from '../lib/crypto.js';
import { createLogger } from '../lib/logger.js';
import { recordAudit } from '../modules/audit/audit.service.js';
import { hashPassword, passwordSchema, usernameSchema } from '../modules/auth/passwords.js';
import { revokeAllRefreshTokens } from '../modules/auth/refresh-tokens.js';
import { User } from '../models/user.js';

function temporaryPassword(): string {
  for (;;) {
    const candidate = randomToken(12); // 16 characters
    if (passwordSchema.safeParse(candidate).success) return candidate;
  }
}

async function main(): Promise<void> {
  const { values } = parseArgs({
    options: {
      username: { type: 'string' },
      name: { type: 'string' },
      reset: { type: 'boolean', default: false },
    },
  });
  const username = usernameSchema.safeParse(values.username ?? '');
  if (!username.success) {
    throw new Error('Give --username (3 to 30 letters, numbers, dots or underscores).');
  }

  if (existsSync('.env')) process.loadEnvFile('.env');
  const config = loadConfig();
  const deps = createDeps(config, createLogger({ ...config, logLevel: 'warn' }));
  await connectDatabase(config.mongo.uri, deps.logger);
  await initModels();

  try {
    const password = temporaryPassword();
    const passwordHash = await hashPassword(password, config.auth.bcryptRounds);
    const existing = await User.findOne({ username: username.data }).lean();

    if (existing) {
      if (!values.reset) throw new Error(`"${username.data}" already exists. Add --reset to give it a new password.`);
      if (!existing.roles.includes('admin')) throw new Error(`"${username.data}" is not an admin account.`);
      await User.updateOne(
        { _id: existing._id },
        { $set: { passwordHash, mustChangePassword: true, status: 'active' }, $inc: { tokenVersion: 1 } },
      );
      await revokeAllRefreshTokens(deps, existing._id, 'admin_reset');
      await recordAudit({ action: 'admin.password_reset_by_script', target: { kind: 'user', id: existing._id } });
      console.log(`Password reset for admin "${username.data}".`);
    } else {
      if (values.reset) throw new Error(`"${username.data}" doesn't exist; leave out --reset to create it.`);
      const fullName = values.name?.trim();
      if (!fullName) throw new Error('Give --name "Full Name" for a new admin.');
      const [user] = await User.create([
        { username: username.data, fullName, passwordHash, roles: ['admin'], mustChangePassword: true },
      ]);
      await recordAudit({ action: 'admin.created_by_script', target: { kind: 'user', id: user!._id } });
      console.log(`Admin "${username.data}" created.`);
    }
    console.log(`Temporary password (shown once): ${password}`);
    console.log('Sign in to the admin app with it; you will be asked to choose a new password.');
  } finally {
    await disconnectDatabase();
  }
}

main().catch((err: unknown) => {
  console.error(err instanceof Error ? err.message : err);
  process.exit(1);
});
