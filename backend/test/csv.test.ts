import { describe, expect, it } from 'vitest';
import { CsvError, parseCsv, toCsv } from '../src/lib/csv.js';

describe('parseCsv', () => {
  it('reads quoted fields with commas, quotes and line breaks; CRLF or LF; skips blank lines', () => {
    const text = '﻿id,name,note\r\n1,"Dela Cruz, Juan","He said ""hi"""\n\n2,  Maria  ,"two\nlines"\r\n';
    expect(parseCsv(text)).toEqual({
      header: ['id', 'name', 'note'],
      rows: [
        { line: 2, cells: ['1', 'Dela Cruz, Juan', 'He said "hi"'] },
        { line: 4, cells: ['2', 'Maria', 'two\nlines'] },
      ],
    });
  });

  it('keeps empty cells and a last line without a line break', () => {
    expect(parseCsv('a,b,c\n1,,3').rows).toEqual([{ line: 2, cells: ['1', '', '3'] }]);
    expect(parseCsv('a,b\n"",""').rows).toEqual([{ line: 2, cells: ['', ''] }]);
  });

  it('reports a quote that is never closed', () => {
    expect(() => parseCsv('a,b\n1,"oops\n2,3\n')).toThrow(CsvError);
  });
});

describe('toCsv', () => {
  it('starts with a BOM, quotes what needs quoting, and neutralises formulas', () => {
    const csv = toCsv(['name', 'note', 'n'], [
      ['Peña, Ana', 'said "ok"', 5],
      ['=SUM(A1:A9)', '+63 917', -3],
      [null, undefined, 0],
    ]);
    expect(csv).toBe('﻿name,note,n\r\n"Peña, Ana","said ""ok""",5\r\n\'=SUM(A1:A9),\'+63 917,-3\r\n,,0\r\n');
  });

  it('round-trips through parseCsv', () => {
    const csv = toCsv(['a', 'b'], [['x,y', 'line\nbreak']]);
    expect(parseCsv(csv).rows[0]!.cells).toEqual(['x,y', 'line\nbreak']);
  });
});
