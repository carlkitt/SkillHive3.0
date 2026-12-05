import PDFDocument from 'pdfkit';

/**
 * Renders a report as an A4 landscape table: title, a line about the range, the table with its
 * header repeated on every page, optional totals, and "Page n of m". Uses the PDF's built-in
 * Helvetica, which has no peso sign, so "₱" is written as "PHP ".
 */

export interface PdfColumn {
  label: string;
  /** Share of the page width, relative to the other columns. */
  weight: number;
  align?: 'left' | 'right';
}

export interface PdfTable {
  title: string;
  subtitle: string;
  columns: PdfColumn[];
  rows: string[][];
  totals?: string[];
  note?: string;
}

const HONEY = '#F7A21B';
const PROPOLIS = '#22180F';
const CLOUD = '#F4F4F8';
const MUTED = '#6B6460';
const ROW_HEIGHT = 15;
const FONT_SIZE = 8;

const pdfText = (value: string) => value.replaceAll('₱', 'PHP ').replace(/[\r\n\t]+/g, ' ');

export function renderTablePdf(table: PdfTable): Promise<Buffer> {
  return new Promise((resolve, reject) => {
    const doc = new PDFDocument({
      size: 'A4',
      layout: 'landscape',
      margin: 36,
      bufferPages: true,
      info: { Title: pdfText(table.title), Author: 'SkillHive', Producer: 'SkillHive' },
    });
    const chunks: Buffer[] = [];
    doc.on('data', (chunk: Buffer) => chunks.push(chunk));
    doc.on('end', () => resolve(Buffer.concat(chunks)));
    doc.on('error', reject);

    const left = doc.page.margins.left;
    const width = doc.page.width - doc.page.margins.left - doc.page.margins.right;
    const bottom = doc.page.height - doc.page.margins.bottom - 18;
    const totalWeight = table.columns.reduce((s, c) => s + c.weight, 0);
    const widths = table.columns.map((c) => (c.weight / totalWeight) * width);

    /** Shortens text with "…" until it fits its column. */
    const fit = (text: string, w: number) => {
      const max = w - 6;
      if (doc.widthOfString(text) <= max) return text;
      let cut = text;
      while (cut.length > 1 && doc.widthOfString(`${cut}…`) > max) cut = cut.slice(0, -1);
      return `${cut}…`;
    };

    const drawRow = (cells: string[], y: number, opts: { bold?: boolean; fill?: string; color?: string } = {}) => {
      if (opts.fill) doc.rect(left, y, width, ROW_HEIGHT).fill(opts.fill);
      doc.font(opts.bold ? 'Helvetica-Bold' : 'Helvetica').fontSize(FONT_SIZE).fillColor(opts.color ?? PROPOLIS);
      let x = left;
      table.columns.forEach((col, i) => {
        const text = fit(pdfText(cells[i] ?? ''), widths[i]!);
        doc.text(text, x + 3, y + 4, { width: widths[i]! - 6, align: col.align ?? 'left', lineBreak: false });
        x += widths[i]!;
      });
    };

    const header = (first: boolean): number => {
      let y = doc.page.margins.top;
      if (first) {
        doc.font('Helvetica-Bold').fontSize(16).fillColor(PROPOLIS).text(pdfText(table.title), left, y);
        y = doc.y + 2;
        doc.font('Helvetica').fontSize(9).fillColor(MUTED).text(pdfText(table.subtitle), left, y);
        y = doc.y + 10;
      }
      drawRow(
        table.columns.map((c) => c.label),
        y,
        { bold: true, fill: HONEY },
      );
      return y + ROW_HEIGHT;
    };

    let y = header(true);
    if (table.rows.length === 0) {
      doc.font('Helvetica').fontSize(9).fillColor(MUTED).text('Nothing in this range.', left + 3, y + 6);
      y += ROW_HEIGHT * 2;
    }
    table.rows.forEach((row, i) => {
      if (y + ROW_HEIGHT > bottom) {
        doc.addPage();
        y = header(false);
      }
      drawRow(row, y, i % 2 === 1 ? { fill: CLOUD } : {});
      y += ROW_HEIGHT;
    });
    if (table.totals) {
      if (y + ROW_HEIGHT > bottom) {
        doc.addPage();
        y = header(false);
      }
      doc.moveTo(left, y).lineTo(left + width, y).lineWidth(0.8).strokeColor(PROPOLIS).stroke();
      drawRow(table.totals, y, { bold: true });
      y += ROW_HEIGHT;
    }
    if (table.note) {
      doc.font('Helvetica-Oblique').fontSize(8).fillColor(MUTED).text(pdfText(table.note), left, Math.min(y + 8, bottom), { width });
    }

    const range = doc.bufferedPageRange();
    for (let i = range.start; i < range.start + range.count; i++) {
      doc.switchToPage(i);
      // Inside the bottom margin: lift the margin while writing, or PDFKit would start a new page.
      const margins = doc.page.margins;
      const kept = margins.bottom;
      margins.bottom = 0;
      doc
        .font('Helvetica')
        .fontSize(7)
        .fillColor(MUTED)
        .text(`SkillHive · Page ${i + 1} of ${range.count}`, left, doc.page.height - kept + 10, { width, align: 'right', lineBreak: false });
      margins.bottom = kept;
    }
    doc.end();
  });
}
