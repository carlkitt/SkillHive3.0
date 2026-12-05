/**
 * Reads a phpMyAdmin / mysqldump file: CREATE TABLE column lists and INSERT rows. Nothing is
 * executed; the text is parsed. Enough for SkillHive 1's dump, including git merge-conflict
 * markers left in the file (each block is resolved to one side before parsing).
 */

export type SqlValue = string | number | null;

export interface SqlTable {
  name: string;
  /** Column → declared type ("datetime", "timestamp", "int(11)"), lower-case, from CREATE TABLE. */
  columnTypes: Map<string, string>;
  /** Rows keyed by lower-case column name (each INSERT names its own columns). */
  rows: Record<string, SqlValue>[];
}

export interface SqlDump {
  tables: Map<string, SqlTable>;
  /** Merge-conflict blocks found and resolved. */
  conflictBlocks: number;
}

export class DumpError extends Error {
  override name = 'DumpError';
  constructor(
    message: string,
    readonly line: number,
  ) {
    super(`Line ${line}: ${message}`);
  }
}

export type ConflictSide = 'first' | 'second';

const START = /^<{7,}(\s.*)?$/;
const MIDDLE = /^={7,}\s*$/;
const END = /^>{7,}(\s.*)?$/;

/**
 * Keeps one side of every `<<<<<<< / ======= / >>>>>>>` block. Dropped lines become empty lines,
 * so line numbers in later errors still match the file.
 */
export function resolveConflicts(text: string, keep: ConflictSide = 'second'): { text: string; blocks: number } {
  const lines = text.split(/\r?\n/);
  let state: 'out' | 'first' | 'second' = 'out';
  let blocks = 0;
  let startLine = 0;
  const out = lines.map((line, i) => {
    if (START.test(line)) {
      if (state !== 'out') throw new DumpError('A merge-conflict block starts inside another one.', i + 1);
      state = 'first';
      startLine = i + 1;
      blocks++;
      return '';
    }
    if (state === 'first' && MIDDLE.test(line)) {
      state = 'second';
      return '';
    }
    if (END.test(line)) {
      if (state !== 'second') throw new DumpError('A merge-conflict block ends without starting.', i + 1);
      state = 'out';
      return '';
    }
    if (state === 'out' || state === (keep === 'first' ? 'first' : 'second')) return line;
    return '';
  });
  if (state !== 'out') throw new DumpError('A merge-conflict block is never closed.', startLine);
  return { text: out.join('\n'), blocks };
}

interface Statement {
  text: string;
  line: number;
}

/** Splits on `;` outside strings, quoted names and comments; comments are dropped. */
function splitStatements(text: string): Statement[] {
  const statements: Statement[] = [];
  let current = '';
  let line = 1;
  let startLine = 1;
  let i = 0;
  const atLineStart = () => /(^|\n)[ \t]*$/.test(current) || current.trim() === '';

  while (i < text.length) {
    const ch = text[i]!;
    const next = text[i + 1];
    if (ch === '\n') line++;

    if (ch === "'" || ch === '"' || ch === '`') {
      const quote = ch;
      let j = i + 1;
      for (; j < text.length; j++) {
        const c = text[j]!;
        if (c === '\n') line++;
        if (c === '\\' && quote !== '`') {
          j++;
          if (text[j] === '\n') line++;
          continue;
        }
        if (c === quote) {
          if (text[j + 1] === quote) {
            j++;
            continue;
          }
          break;
        }
      }
      if (j >= text.length) throw new DumpError('A quoted value is never closed.', startLine);
      if (current.trim() === '') startLine = line;
      current += text.slice(i, j + 1);
      i = j + 1;
      continue;
    }
    if (ch === '-' && next === '-' && (text[i + 2] === ' ' || text[i + 2] === '\t' || text[i + 2] === '\n' || text[i + 2] === '\r' || i + 2 >= text.length)) {
      while (i < text.length && text[i] !== '\n') i++;
      continue;
    }
    if (ch === '#' && atLineStart()) {
      while (i < text.length && text[i] !== '\n') i++;
      continue;
    }
    if (ch === '/' && next === '*') {
      const end = text.indexOf('*/', i + 2);
      if (end < 0) throw new DumpError('A /* comment */ is never closed.', line);
      for (let k = i; k < end; k++) if (text[k] === '\n') line++;
      i = end + 2;
      continue;
    }
    if (ch === ';') {
      if (current.trim()) statements.push({ text: current.trim(), line: startLine });
      current = '';
      i++;
      continue;
    }
    if (current.trim() === '' && !/\s/.test(ch)) startLine = line;
    current += ch;
    i++;
  }
  if (current.trim()) statements.push({ text: current.trim(), line: startLine });
  return statements;
}

/** A tiny cursor over one statement. */
class Cursor {
  i = 0;
  constructor(
    readonly s: string,
    readonly line: number,
  ) {}
  fail(message: string): never {
    throw new DumpError(message, this.line + (this.s.slice(0, this.i).match(/\n/g)?.length ?? 0));
  }
  skipSpace(): void {
    while (this.i < this.s.length && /\s/.test(this.s[this.i]!)) this.i++;
  }
  peek(): string {
    this.skipSpace();
    return this.s[this.i] ?? '';
  }
  expect(ch: string): void {
    if (this.peek() !== ch) this.fail(`Expected "${ch}".`);
    this.i++;
  }
  word(): string {
    this.skipSpace();
    const m = /^[A-Za-z_][A-Za-z0-9_]*/.exec(this.s.slice(this.i));
    if (!m) this.fail('Expected a word.');
    this.i += m[0].length;
    return m[0];
  }
  identifier(): string {
    if (this.peek() === '`') {
      const end = this.s.indexOf('`', this.i + 1);
      if (end < 0) this.fail('A `name` is never closed.');
      const name = this.s.slice(this.i + 1, end);
      this.i = end + 1;
      return name;
    }
    return this.word();
  }
  value(): SqlValue {
    const ch = this.peek();
    if (ch === "'" || ch === '"') return this.string(ch);
    const rest = this.s.slice(this.i);
    const num = /^[-+]?(\d+\.?\d*|\.\d+)(e[-+]?\d+)?/i.exec(rest);
    if (num) {
      this.i += num[0].length;
      return Number(num[0]);
    }
    const bare = /^[A-Za-z_][A-Za-z0-9_]*(\(\))?/.exec(rest);
    if (bare) {
      this.i += bare[0].length;
      const upper = bare[0].toUpperCase();
      if (upper === 'NULL') return null;
      if (upper === 'TRUE') return 1;
      if (upper === 'FALSE') return 0;
      return bare[0]; // e.g. CURRENT_TIMESTAMP: kept as text
    }
    return this.fail('Expected a value.');
  }
  private string(quote: string): string {
    this.i++;
    let out = '';
    while (this.i < this.s.length) {
      const c = this.s[this.i]!;
      if (c === '\\') {
        const e = this.s[this.i + 1] ?? '';
        out += ESCAPES[e] ?? (e === '%' || e === '_' ? `\\${e}` : e);
        this.i += 2;
        continue;
      }
      if (c === quote) {
        if (this.s[this.i + 1] === quote) {
          out += quote;
          this.i += 2;
          continue;
        }
        this.i++;
        return out;
      }
      out += c;
      this.i++;
    }
    return this.fail('A quoted value is never closed.');
  }
}

const ESCAPES: Record<string, string> = { '0': '\0', b: '\b', n: '\n', r: '\r', t: '\t', Z: '\x1a', "'": "'", '"': '"', '\\': '\\' };

function tableOf(tables: Map<string, SqlTable>, name: string): SqlTable {
  const key = name.toLowerCase();
  let t = tables.get(key);
  if (!t) {
    t = { name: key, columnTypes: new Map(), rows: [] };
    tables.set(key, t);
  }
  return t;
}

function parseCreateTable(st: Statement, tables: Map<string, SqlTable>): void {
  const c = new Cursor(st.text, st.line);
  c.word(); // CREATE
  c.word(); // TABLE
  if (/^IF\b/i.test(st.text.slice(c.i).trim())) {
    c.word();
    c.word();
    c.word(); // IF NOT EXISTS
  }
  const table = tableOf(tables, c.identifier());
  const open = st.text.indexOf('(', c.i);
  const close = st.text.lastIndexOf(')');
  if (open < 0 || close < open) return;
  // One definition per line in dumps; column lines start with a quoted name.
  for (const raw of st.text.slice(open + 1, close).split('\n')) {
    const m = /^\s*`([^`]+)`\s+([a-z]+(\([^)]*\))?)/i.exec(raw);
    if (m) table.columnTypes.set(m[1]!.toLowerCase(), m[2]!.toLowerCase());
  }
}

function parseInsert(st: Statement, tables: Map<string, SqlTable>): void {
  const c = new Cursor(st.text, st.line);
  c.word(); // INSERT
  let w = c.word().toUpperCase();
  while (w === 'IGNORE' || w === 'LOW_PRIORITY' || w === 'DELAYED' || w === 'HIGH_PRIORITY') w = c.word().toUpperCase();
  if (w !== 'INTO') c.fail('Expected INSERT INTO.');
  const table = tableOf(tables, c.identifier());

  let columns: string[];
  if (c.peek() === '(') {
    c.expect('(');
    columns = [];
    for (;;) {
      columns.push(c.identifier().toLowerCase());
      if (c.peek() === ',') {
        c.i++;
        continue;
      }
      c.expect(')');
      break;
    }
  } else {
    columns = [...table.columnTypes.keys()];
    if (columns.length === 0) c.fail(`INSERT into ${table.name} names no columns and its CREATE TABLE wasn't found.`);
  }
  if (c.word().toUpperCase() !== 'VALUES') c.fail('Expected VALUES.');

  for (;;) {
    c.expect('(');
    const values: SqlValue[] = [];
    for (;;) {
      values.push(c.value());
      if (c.peek() === ',') {
        c.i++;
        continue;
      }
      c.expect(')');
      break;
    }
    if (values.length !== columns.length) {
      c.fail(`A row of ${table.name} has ${values.length} values for ${columns.length} columns.`);
    }
    table.rows.push(Object.fromEntries(columns.map((col, k) => [col, values[k]!])));
    if (c.peek() === ',') {
      c.i++;
      continue;
    }
    c.skipSpace();
    if (c.i < c.s.length && !/^ON\s+DUPLICATE/i.test(c.s.slice(c.i))) c.fail('Unexpected text after the rows.');
    break;
  }
}

/** Parses a whole dump. Throws DumpError (with the line) on anything it can't read. */
export function parseSqlDump(text: string, options: { conflictSide?: ConflictSide } = {}): SqlDump {
  const input = text.charCodeAt(0) === 0xfeff ? text.slice(1) : text;
  const resolved = resolveConflicts(input, options.conflictSide ?? 'second');
  const tables = new Map<string, SqlTable>();
  for (const st of splitStatements(resolved.text)) {
    if (/^CREATE\s+TABLE\b/i.test(st.text)) parseCreateTable(st, tables);
    else if (/^(INSERT|REPLACE)\b/i.test(st.text)) parseInsert(st, tables);
  }
  return { tables, conflictBlocks: resolved.blocks };
}
