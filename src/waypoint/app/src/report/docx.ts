// The report as a Word document (.docx), written in the browser with no library:
// WordprocessingML parts in a zip. Cover page, a table of contents Word fills in when the
// file is opened, one heading per section, tables whose header row repeats on every page,
// and page numbers in the footer. US Letter, Calibri.
import { xml, zipStored } from '../export/writers';
import type { ReportDoc, ReportTable, Value } from './build';

const W = 'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"';
const PAGE_W = 12240, PAGE_H = 15840, MARGIN = 1080, TEXT_W = PAGE_W - 2 * MARGIN;

function run(text: string, props = ''): string {
  return `<w:r>${props ? `<w:rPr>${props}</w:rPr>` : ''}<w:t xml:space="preserve">${xml(text)}</w:t></w:r>`;
}
function para(text: string, style?: string, extra = ''): string {
  return `<w:p><w:pPr>${style ? `<w:pStyle w:val="${style}"/>` : ''}${extra}</w:pPr>${text ? run(text) : ''}</w:p>`;
}
const pageBreak = '<w:p><w:r><w:br w:type="page"/></w:r></w:p>';

function cellText(v: Value): string {
  return v == null ? '' : typeof v === 'number' ? v.toLocaleString('en-US', { maximumFractionDigits: 1 }) : v;
}

function tableXml(t: { columns: string[]; numeric: boolean[]; rows: Value[][] }, widths?: number[]): string {
  const cols = t.columns.length;
  const w = widths ?? t.columns.map(() => Math.floor(TEXT_W / cols));
  const cell = (v: Value, i: number, header: boolean) =>
    `<w:tc><w:tcPr><w:tcW w:w="${w[i]}" w:type="dxa"/>${header ? '<w:shd w:val="clear" w:color="auto" w:fill="E7EEF7"/>' : ''}</w:tcPr>`
    + `<w:p><w:pPr><w:pStyle w:val="TableText"/>${t.numeric[i] ? '<w:jc w:val="right"/>' : ''}</w:pPr>${run(cellText(v), header ? '<w:b/>' : '')}</w:p></w:tc>`;
  const header = `<w:tr><w:trPr><w:tblHeader/><w:cantSplit/></w:trPr>${t.columns.map((c, i) => cell(c, i, true)).join('')}</w:tr>`;
  const body = t.rows.map((r) => `<w:tr><w:trPr><w:cantSplit/></w:trPr>${r.map((v, i) => cell(v, i, false)).join('')}</w:tr>`).join('');
  return `<w:tbl><w:tblPr><w:tblStyle w:val="ReportTable"/><w:tblW w:w="${TEXT_W}" w:type="dxa"/><w:tblLayout w:type="fixed"/></w:tblPr>`
    + `<w:tblGrid>${w.map((x) => `<w:gridCol w:w="${x}"/>`).join('')}</w:tblGrid>${header}${body}</w:tbl>`;
}

/**
 * Column widths: every column is at least as wide as its longest word (so words never break
 * in the middle), and the rest of the page width goes to the columns with the longest text.
 */
function widthsFor(t: ReportTable): number[] {
  const CHAR = 95, PAD = 180; // twips per character at the table font size, and cell margins
  const sample = t.rows.slice(0, 300);
  const texts = t.columns.map((c, i) => [c, ...sample.map((r) => cellText(r[i]))]);
  const minW = texts.map((list) => PAD + CHAR * Math.max(...list.flatMap((s) => s.split(/\s+/).map((w) => w.length))));
  const avg = texts.map((list) => list.reduce((a, s) => a + s.length, 0) / list.length);
  let w = minW.map((m) => Math.min(m, Math.floor(TEXT_W * 0.4)));
  const spare = TEXT_W - w.reduce((a, b) => a + b, 0);
  if (spare > 0) {
    const total = avg.reduce((a, b) => a + b, 0) || 1;
    w = w.map((x, i) => x + Math.floor((avg[i] / total) * spare));
  } else {
    const scale = TEXT_W / w.reduce((a, b) => a + b, 0);
    w = w.map((x) => Math.floor(x * scale));
  }
  w[w.length - 1] += TEXT_W - w.reduce((a, b) => a + b, 0);
  return w;
}

function body(doc: ReportDoc): string {
  const parts: string[] = [];
  parts.push(para(doc.title, 'Title'), para(doc.subtitle, 'Subtitle'));
  parts.push(para(`Scope: ${doc.scope}`), para(`Generated ${doc.generated} by Wagonmaster Waypoint.`), para('This report contains project data. Handle it as confidential.', 'Note'));
  parts.push(pageBreak, para('Contents', 'TOCHeading'));
  // A table of contents field; Word asks to update it when the document opens (settings.xml).
  parts.push('<w:p><w:r><w:fldChar w:fldCharType="begin" w:dirty="true"/></w:r><w:r><w:instrText xml:space="preserve"> TOC \\o "1-2" \\h \\z \\u </w:instrText></w:r>'
    + '<w:r><w:fldChar w:fldCharType="separate"/></w:r>' + run('Open in Word and update fields to show the contents.') + '<w:r><w:fldChar w:fldCharType="end"/></w:r></w:p>');
  for (const s of doc.sections) {
    parts.push(pageBreak, para(s.title, 'Heading1'), para(s.intro));
    if (s.facts.length) parts.push(tableXml({ columns: ['Item', 'Value'], numeric: [false, false], rows: s.facts }, [Math.floor(TEXT_W * 0.45), TEXT_W - Math.floor(TEXT_W * 0.45)]));
    for (const t of s.tables) {
      parts.push(para(t.caption, 'Heading2'));
      parts.push(t.rows.length ? tableXml(t, widthsFor(t)) : para('None.'));
      if (t.omitted) parts.push(para(`${t.omitted.toLocaleString('en-US')} more rows are not shown. Raise the row limit, or download the table from the report.`, 'Note'));
    }
  }
  const sect = `<w:sectPr><w:footerReference w:type="default" r:id="rIdFooter"/><w:pgSz w:w="${PAGE_W}" w:h="${PAGE_H}"/>`
    + `<w:pgMar w:top="${MARGIN}" w:right="${MARGIN}" w:bottom="${MARGIN}" w:left="${MARGIN}" w:header="720" w:footer="540" w:gutter="0"/><w:titlePg/></w:sectPr>`;
  return `<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:document ${W}><w:body>${parts.join('')}${sect}</w:body></w:document>`;
}

const styles = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:styles ${W}>`
  + '<w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii="Calibri" w:hAnsi="Calibri" w:cs="Calibri" w:eastAsia="Calibri"/><w:sz w:val="21"/><w:szCs w:val="21"/><w:lang w:val="en-US"/></w:rPr></w:rPrDefault>'
  + '<w:pPrDefault><w:pPr><w:spacing w:after="120" w:line="264" w:lineRule="auto"/></w:pPr></w:pPrDefault></w:docDefaults>'
  + '<w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/><w:qFormat/></w:style>'
  + '<w:style w:type="paragraph" w:styleId="Title"><w:name w:val="Title"/><w:basedOn w:val="Normal"/><w:qFormat/><w:pPr><w:spacing w:before="2400" w:after="240"/></w:pPr><w:rPr><w:b/><w:color w:val="1F3864"/><w:sz w:val="52"/></w:rPr></w:style>'
  + '<w:style w:type="paragraph" w:styleId="Subtitle"><w:name w:val="Subtitle"/><w:basedOn w:val="Normal"/><w:qFormat/><w:pPr><w:spacing w:after="480"/></w:pPr><w:rPr><w:color w:val="595959"/><w:sz w:val="28"/></w:rPr></w:style>'
  + '<w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="heading 1"/><w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:qFormat/><w:pPr><w:keepNext/><w:spacing w:before="0" w:after="160"/><w:outlineLvl w:val="0"/></w:pPr><w:rPr><w:b/><w:color w:val="1F3864"/><w:sz w:val="36"/></w:rPr></w:style>'
  + '<w:style w:type="paragraph" w:styleId="Heading2"><w:name w:val="heading 2"/><w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:qFormat/><w:pPr><w:keepNext/><w:spacing w:before="280" w:after="100"/><w:outlineLvl w:val="1"/></w:pPr><w:rPr><w:b/><w:color w:val="2F5496"/><w:sz w:val="26"/></w:rPr></w:style>'
  + '<w:style w:type="paragraph" w:styleId="TOCHeading"><w:name w:val="TOC Heading"/><w:basedOn w:val="Heading1"/><w:pPr><w:outlineLvl w:val="9"/></w:pPr></w:style>'
  + '<w:style w:type="paragraph" w:styleId="TOC1"><w:name w:val="toc 1"/><w:basedOn w:val="Normal"/><w:pPr><w:spacing w:after="60"/></w:pPr></w:style>'
  + '<w:style w:type="paragraph" w:styleId="TOC2"><w:name w:val="toc 2"/><w:basedOn w:val="Normal"/><w:pPr><w:spacing w:after="40"/><w:ind w:left="240"/></w:pPr></w:style>'
  + '<w:style w:type="paragraph" w:styleId="TableText"><w:name w:val="Table Text"/><w:basedOn w:val="Normal"/><w:pPr><w:spacing w:after="0" w:line="240" w:lineRule="auto"/></w:pPr><w:rPr><w:sz w:val="17"/><w:szCs w:val="17"/></w:rPr></w:style>'
  + '<w:style w:type="paragraph" w:styleId="Note"><w:name w:val="Note"/><w:basedOn w:val="Normal"/><w:rPr><w:i/><w:color w:val="595959"/><w:sz w:val="18"/></w:rPr></w:style>'
  + '<w:style w:type="paragraph" w:styleId="Footer"><w:name w:val="footer"/><w:basedOn w:val="Normal"/><w:pPr><w:jc w:val="center"/><w:spacing w:after="0"/></w:pPr><w:rPr><w:color w:val="595959"/><w:sz w:val="16"/></w:rPr></w:style>'
  + '<w:style w:type="table" w:styleId="ReportTable"><w:name w:val="Report Table"/><w:tblPr><w:tblBorders>'
  + ['top', 'left', 'bottom', 'right', 'insideH', 'insideV'].map((b) => `<w:${b} w:val="single" w:sz="4" w:space="0" w:color="A6A6A6"/>`).join('')
  + '</w:tblBorders><w:tblCellMar><w:top w:w="40" w:type="dxa"/><w:left w:w="80" w:type="dxa"/><w:bottom w:w="40" w:type="dxa"/><w:right w:w="80" w:type="dxa"/></w:tblCellMar></w:tblPr></w:style>'
  + '</w:styles>';

const footer = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:ftr ${W}><w:p><w:pPr><w:pStyle w:val="Footer"/></w:pPr>`
  + run('Wagonmaster Waypoint · Page ') + '<w:r><w:fldChar w:fldCharType="begin"/></w:r><w:r><w:instrText xml:space="preserve"> PAGE </w:instrText></w:r><w:r><w:fldChar w:fldCharType="separate"/></w:r><w:r><w:t>1</w:t></w:r><w:r><w:fldChar w:fldCharType="end"/></w:r>'
  + '</w:p></w:ftr>';

export function docxFiles(doc: ReportDoc): Record<string, string> {
  return {
    '[Content_Types].xml': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      + '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/>'
      + '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
      + '<Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>'
      + '<Override PartName="/word/settings.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.settings+xml"/>'
      + '<Override PartName="/word/footer1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml"/>'
      + '<Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>'
      + '</Types>',
    '_rels/.rels': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      + '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
      + '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>'
      + '</Relationships>',
    'docProps/core.xml': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" xmlns:dc="http://purl.org/dc/elements/1.1/">'
      + `<dc:title>${xml(doc.title)}</dc:title><dc:creator>Wagonmaster Waypoint</dc:creator></cp:coreProperties>`,
    'word/_rels/document.xml.rels': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      + '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
      + '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/settings" Target="settings.xml"/>'
      + '<Relationship Id="rIdFooter" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/footer" Target="footer1.xml"/>'
      + '</Relationships>',
    'word/settings.xml': `<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:settings ${W}><w:updateFields w:val="true"/><w:defaultTabStop w:val="720"/></w:settings>`,
    'word/styles.xml': styles,
    'word/footer1.xml': footer,
    'word/document.xml': body(doc),
  };
}

export function toDocx(doc: ReportDoc): Uint8Array<ArrayBuffer> {
  return zipStored(docxFiles(doc));
}
