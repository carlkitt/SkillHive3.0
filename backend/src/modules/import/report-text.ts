import type { ConflictSide } from './sql-dump.js';
import type { ImportReport } from './v1-import.js';

/** The import report as plain text for the terminal: a row per v1 table, then totals and warnings. */
export function formatImportReport(report: ImportReport, file: string, side: ConflictSide): string {
  const out: string[] = [];
  const line = (s = '') => out.push(s);
  line(report.dryRun ? 'SkillHive 1 import: DRY RUN (nothing written; add --apply to write)' : 'SkillHive 1 import: DONE');
  line(`File: ${file}`);
  if (report.conflictBlocks) line(`The dump has ${report.conflictBlocks} merge-conflict blocks; kept the ${side} side of each.`);
  line();
  line(`${'v1 table'.padEnd(26)}${'rows'.padStart(6)}${'imported'.padStart(10)}${'skipped'.padStart(9)}  why`);
  for (const t of report.tables) {
    const skipped = Object.values(t.skipped).reduce((a, b) => a + b, 0);
    const reasons = Object.entries(t.skipped)
      .filter(([why]) => why !== 'not carried over' && why !== 'unknown table')
      .map(([why, n]) => `${why} (${n})`);
    const why = [...(t.note ? [t.note] : []), ...reasons].join('; ');
    line(`${t.table.padEnd(26)}${String(t.rows).padStart(6)}${String(t.imported).padStart(10)}${String(skipped).padStart(9)}  ${why}`);
  }
  line();
  line(`${report.dryRun ? 'Would create' : 'Created'}: ${Object.entries(report.created).map(([k, v]) => `${k} ${v}`).join(', ')}`);
  const p = report.passwords;
  line(`Passwords: ${p.bcryptKept} bcrypt hashes kept, ${p.plainTextHashed} plain-text passwords hashed, ${p.replaced} replaced. Everyone picks a new password at first login.`);
  const pic = report.pictures;
  line(`Pictures: ${pic.found} found${report.dryRun ? '' : `, ${pic.saved} saved`}, ${pic.missing} not found${pic.unreadable ? `, ${pic.unreadable} unreadable` : ''}.`);
  if (report.warnings.length) {
    line();
    line(`Warnings (${report.warnings.length}):`);
    for (const w of report.warnings) line(`  - ${w}`);
  }
  return out.join('\n');
}
