import { describe, expect, it } from 'vitest';
import { DumpError, parseSqlDump, resolveConflicts } from '../src/modules/import/sql-dump.js';

describe('resolveConflicts', () => {
  const text = ['a', '<<<<<<<< HEAD:x.sql', 'old', '========', 'new', '>>>>>>>> 1234 (msg):y.sql', 'b'].join('\n');

  it('keeps one side of each block and keeps line numbers', () => {
    expect(resolveConflicts(text)).toEqual({ text: ['a', '', '', '', 'new', '', 'b'].join('\n'), blocks: 1 });
    expect(resolveConflicts(text, 'first').text.split('\n')[2]).toBe('old');
    expect(resolveConflicts('no markers').blocks).toBe(0);
  });

  it('refuses blocks that are never closed or nested', () => {
    expect(() => resolveConflicts('<<<<<<< a\nx\n=======\ny')).toThrow(DumpError);
    expect(() => resolveConflicts('<<<<<<< a\n<<<<<<< b\n')).toThrow(/inside another/);
    expect(() => resolveConflicts('>>>>>>> a')).toThrow(/without starting/);
  });
});

describe('parseSqlDump', () => {
  it('reads rows with MySQL escapes, NULL, numbers, and ; or -- inside strings', () => {
    const dump = parseSqlDump(`-- comment; with a semicolon
/*!40101 SET NAMES utf8mb4 */;
CREATE TABLE \`people\` (
  \`id\` int(11) NOT NULL,
  \`Name\` varchar(20) DEFAULT NULL,
  \`seen_at\` timestamp NULL DEFAULT NULL
) ENGINE=InnoDB;
INSERT INTO \`people\` (\`id\`, \`Name\`, \`seen_at\`) VALUES
(1, 'O\\'Brien; -- not a comment', '2025-01-02 03:04:05'),
(-2, 'It''s a\\nnew line \\\\ ok', NULL);
INSERT INTO \`people\` VALUES (3.5, "dq \\"x\\"", NULL);
`);
    const people = dump.tables.get('people')!;
    expect(people.columnTypes.get('name')).toBe('varchar(20)');
    expect(people.columnTypes.get('seen_at')).toBe('timestamp');
    expect(people.rows).toEqual([
      { id: 1, name: "O'Brien; -- not a comment", seen_at: '2025-01-02 03:04:05' },
      { id: -2, name: "It's a\nnew line \\ ok", seen_at: null },
      { id: 3.5, name: 'dq "x"', seen_at: null },
    ]);
  });

  it('adds up several INSERTs of one table, each with its own columns, and lists empty tables', () => {
    const dump = parseSqlDump(
      'CREATE TABLE `t` (\n  `a` int(11)\n);\nCREATE TABLE `empty` (\n  `x` int(11)\n);\n' +
        'INSERT INTO `t` (`a`) VALUES (1);\nINSERT INTO `t` (`a`, `b`) VALUES (2, \'two\');',
    );
    expect(dump.tables.get('t')!.rows).toEqual([{ a: 1 }, { a: 2, b: 'two' }]);
    expect(dump.tables.get('empty')!.rows).toEqual([]);
  });

  it('resolves merge-conflict blocks before reading', () => {
    const dump = parseSqlDump(
      ['CREATE TABLE `t` (\n  `a` int(11)\n);', '<<<<<<< HEAD', 'INSERT INTO `t` (`a`) VALUES (1);', '=======', 'INSERT INTO `t` (`a`) VALUES (2), (3);', '>>>>>>> other'].join('\n'),
    );
    expect(dump.conflictBlocks).toBe(1);
    expect(dump.tables.get('t')!.rows).toEqual([{ a: 2 }, { a: 3 }]);
  });

  it('names the line of a broken row', () => {
    const broken = 'CREATE TABLE `t` (\n  `a` int(11),\n  `b` int(11)\n);\n\nINSERT INTO `t` (`a`, `b`) VALUES\n(1, 2),\n(3);';
    expect(() => parseSqlDump(broken)).toThrow(/Line 8: A row of t has 1 values for 2 columns/);
    expect(() => parseSqlDump("INSERT INTO `t` (`a`) VALUES ('never closed);")).toThrow(DumpError);
  });
});
