/**
 * Small CSV reader and writer (RFC 4180): quoted fields, "" inside quotes, commas and line
 * breaks inside quotes, CRLF or LF. Enough for the roster import and the report exports.
 */

export interface CsvTable {
  /** Header cells as written (trimmed). */
  header: string[];
  /** Each data row with its 1-based line number in the file, for error messages. */
  rows: { line: number; cells: string[] }[];
}

export class CsvError extends Error {
  override name = 'CsvError';
  constructor(
    message: string,
    readonly line: number,
  ) {
    super(message);
  }
}

/** Parses CSV text. Blank lines are skipped; a leading UTF-8 BOM (Excel) is dropped. */
export function parseCsv(text: string): CsvTable {
  const input = text.charCodeAt(0) === 0xfeff ? text.slice(1) : text;
  const records: { line: number; cells: string[] }[] = [];
  let cells: string[] = [];
  let field = '';
  let quoted = false;
  let fieldStarted = false;
  let line = 1;
  let recordLine = 1;

  const endField = () => {
    cells.push(fieldStarted ? field : field.trim());
    field = '';
    fieldStarted = false;
  };
  const endRecord = () => {
    endField();
    if (cells.length > 1 || cells[0] !== '') records.push({ line: recordLine, cells });
    cells = [];
  };

  for (let i = 0; i < input.length; i++) {
    const ch = input[i]!;
    if (quoted) {
      if (ch === '"') {
        if (input[i + 1] === '"') {
          field += '"';
          i++;
        } else {
          quoted = false;
        }
      } else {
        if (ch === '\n') line++;
        field += ch;
      }
      continue;
    }
    if (ch === '"' && field.trim() === '') {
      quoted = true;
      fieldStarted = true;
      field = '';
    } else if (ch === ',') {
      endField();
    } else if (ch === '\r' || ch === '\n') {
      if (ch === '\r' && input[i + 1] === '\n') i++;
      endRecord();
      line++;
      recordLine = line;
    } else if (!(fieldStarted && (ch === ' ' || ch === '\t'))) {
      // (Text after a closing quote, `"abc"def`, is kept rather than failing the whole file.)
      field += ch;
    }
  }
  if (quoted) throw new CsvError('A quoted value is never closed.', recordLine);
  if (field !== '' || fieldStarted || cells.length > 0) endRecord();

  const [head, ...rows] = records;
  return { header: (head?.cells ?? []).map((h) => h.trim()), rows };
}

type Cell = string | number | boolean | Date | null | undefined;

const BOM = String.fromCharCode(0xfeff);

function csvCell(value: Cell): string {
  if (value === null || value === undefined) return '';
  let text = value instanceof Date ? value.toISOString() : String(value);
  // Spreadsheet apps run cells starting with = + - @ as formulas: neutralise them (CSV injection).
  if (typeof value === 'string' && /^[=+\-@\t\r]/.test(text)) text = `'${text}`;
  return /[",\r\n]/.test(text) ? `"${text.replaceAll('"', '""')}"` : text;
}

/** CSV text with a UTF-8 BOM, so Excel opens names like "Peña" correctly. CRLF line ends. */
export function toCsv(header: string[], rows: Cell[][]): string {
  const lines = [header, ...rows].map((r) => r.map(csvCell).join(','));
  return `${BOM}${lines.join('\r\n')}\r\n`;
}
