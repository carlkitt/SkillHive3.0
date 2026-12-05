/**
 * Imports SkillHive 1's MySQL dump into an empty 2.0 database. A dry run unless --apply is given.
 *
 *   npm run import:v1 -- --file .local/skillhivedb-v1.sql                 (report only)
 *   npm run import:v1 -- --file .local/skillhivedb-v1.sql --apply         (writes)
 *
 * Options:
 *   --weeks <1-12>       dated slots made from each weekly v1 time (default 1)
 *   --reset-passwords    don't keep any v1 password; give each user a one-time password from the admin app
 *   --assets <folder>    a SkillHive 1 checkout, to bring avatars and shop pictures
 *   --conflict-side first|second   which side of each merge-conflict block in the dump to keep (default second, the newer)
 *
 * On the server PC (built code): node dist/scripts/import-v1.js --file ...
 */
import { existsSync, readFileSync } from 'node:fs';
import { parseArgs } from 'node:util';
import { loadConfig } from '../config/env.js';
import { connectDatabase, disconnectDatabase } from '../db/connect.js';
import { initModels } from '../db/models.js';
import { createDeps } from '../deps.js';
import { createLogger } from '../lib/logger.js';
import { formatImportReport } from '../modules/import/report-text.js';
import { parseSqlDump } from '../modules/import/sql-dump.js';
import { applyImport, importOptionsFrom, planImport, targetProblems } from '../modules/import/v1-import.js';

async function main(): Promise<void> {
  const { values } = parseArgs({
    options: {
      file: { type: 'string' },
      apply: { type: 'boolean', default: false },
      weeks: { type: 'string', default: '1' },
      'reset-passwords': { type: 'boolean', default: false },
      assets: { type: 'string' },
      'conflict-side': { type: 'string', default: 'second' },
    },
  });
  if (!values.file) throw new Error('Give --file <path to the SkillHive 1 .sql dump>.');
  if (!existsSync(values.file)) throw new Error(`No file at ${values.file}.`);
  const weeks = Number(values.weeks);
  if (!Number.isInteger(weeks) || weeks < 1 || weeks > 12) throw new Error('--weeks must be a whole number from 1 to 12.');
  const side = values['conflict-side'];
  if (side !== 'first' && side !== 'second') throw new Error('--conflict-side must be first or second.');
  if (values.assets && !existsSync(values.assets)) throw new Error(`No folder at ${values.assets}.`);

  if (existsSync('.env')) process.loadEnvFile('.env');
  const config = loadConfig();
  const deps = createDeps(config, createLogger({ ...config, logLevel: 'warn' }));
  const dump = parseSqlDump(readFileSync(values.file, 'utf8'), { conflictSide: side });
  const plan = planImport(dump, importOptionsFrom(deps, { weeks, resetPasswords: values['reset-passwords'], assetsDir: values.assets }));

  await connectDatabase(config.mongo.uri, deps.logger);
  try {
    await initModels();
    if (!values.apply) {
      console.log(formatImportReport(plan.report, values.file, side));
      const problems = await targetProblems();
      console.log();
      console.log(
        problems.length
          ? `This database can't take the import: it already has ${problems.join(', ')}. Point MONGODB_URI at a new database.`
          : 'This database is empty: ready for --apply.',
      );
      return;
    }
    console.log(formatImportReport(await applyImport(deps, plan), values.file, side));
  } finally {
    await disconnectDatabase();
  }
}

main().catch((err: unknown) => {
  console.error(err instanceof Error ? err.message : err);
  process.exit(1);
});
