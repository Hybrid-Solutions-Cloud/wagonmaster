import { act, fireEvent, render, screen, within } from '@testing-library/react';
import { readFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';
import { App } from '../../../src/waypoint/app/src/App';
import { buildModel } from '../../../src/waypoint/app/src/model/build';
import { buildReport, DEFAULT_OPTIONS, estimatePages, optionsFromQuery, optionsToQuery, REPORT_SECTIONS } from '../../../src/waypoint/app/src/report/build';
import { docxFiles, toDocx } from '../../../src/waypoint/app/src/report/docx';
import { readZipEntries } from '../../../src/waypoint/app/src/data/zip';
import { Providers, folderFiles, openFolder, sample } from './helpers';

async function sampleModel() {
  const dir = join(sample, 'json');
  const names = readdirSync(dir).map((f) => f.replace(/\.json$/, ''));
  return buildModel({ datasets: names.map((name) => ({ name })), load: async (n) => JSON.parse(readFileSync(join(dir, n + '.json'), 'utf8').replace(/^﻿/, '')) });
}

test('report options round trip through the address', () => {
  const o = { title: 'Q4 review', sections: ['summary', 'servers'], scope: 'source:VMware', rowLimit: 0 };
  expect(optionsFromQuery(new URLSearchParams(optionsToQuery(o)))).toEqual(o);
  expect(optionsFromQuery(new URLSearchParams(''))).toEqual(DEFAULT_OPTIONS);
  expect(optionsFromQuery(new URLSearchParams('sections=summary,nope')).sections).toEqual(['summary']);
});

test('the report follows the chosen sections, scope and row limit', async () => {
  const m = await sampleModel();
  const all = buildReport(m, null, DEFAULT_OPTIONS, new Date('2026-12-01T10:00:00Z'));
  expect(all.sections.map((s) => s.id)).toEqual(REPORT_SECTIONS.map((s) => s.id));
  expect(all.generated).toBe('2026-12-01 10:00 UTC');
  const servers = all.sections.find((s) => s.id === 'servers')!;
  expect(servers.tables[0].rows).toHaveLength(200);
  expect(servers.tables[0].omitted).toBe(40);

  const hv = buildReport(m, null, { ...DEFAULT_OPTIONS, sections: ['summary', 'servers', 'databases'], scope: 'source:Hyper-V', rowLimit: 0 });
  expect(hv.scope).toBe('Hyper-V servers');
  expect(hv.sections.map((s) => s.id)).toEqual(['summary', 'servers', 'databases']);
  expect(hv.sections[1].tables[0].rows).toHaveLength(60);
  expect(hv.sections[1].tables[0].rows.every((r) => r[1] === 'Hyper-V')).toBe(true);
  const hvSql = m.sqlInstances.filter((i) => i.server?.source === 'Hyper-V').length;
  expect(hv.sections[2].tables[0].rows).toHaveLength(hvSql);
  expect(estimatePages(hv)).toBeLessThan(estimatePages(all));
});

test('Word: the document parts, contents field, headings, repeating table headers and escaped text', async () => {
  const m = await sampleModel();
  const doc = buildReport(m, null, { ...DEFAULT_OPTIONS, title: 'Report <A & B>', rowLimit: 25 });
  const files = docxFiles(doc);
  expect(Object.keys(files).sort()).toEqual(['[Content_Types].xml', '_rels/.rels', 'docProps/core.xml', 'word/_rels/document.xml.rels', 'word/document.xml', 'word/footer1.xml', 'word/settings.xml', 'word/styles.xml']);
  for (const [name, text] of Object.entries(files)) {
    const parsed = new DOMParser().parseFromString(text, 'application/xml');
    expect(parsed.getElementsByTagName('parsererror'), name).toHaveLength(0);
  }
  const body = files['word/document.xml'];
  expect(body).toContain('Report &lt;A &amp; B&gt;');
  expect(body).toContain(' TOC \\o "1-2" \\h \\z \\u ');
  expect(body.match(/<w:pStyle w:val="Heading1"\/>/g)).toHaveLength(doc.sections.length);
  expect(body).toContain('<w:tblHeader/>');
  expect(files['word/settings.xml']).toContain('<w:updateFields w:val="true"/>');
  const entries = await readZipEntries(new Blob([toDocx(doc)]));
  expect(entries).toHaveLength(8);
});

// The builder in the app ----------------------------------------------------------------

let saved: { name: string; blob: Blob }[] = [];
beforeEach(() => {
  saved = [];
  (URL as unknown as { createObjectURL: (b: Blob) => string }).createObjectURL = (b: Blob) => { saved.push({ name: '', blob: b }); return 'blob:x'; };
  (URL as unknown as { revokeObjectURL: () => void }).revokeObjectURL = () => {};
  HTMLAnchorElement.prototype.click = function (this: HTMLAnchorElement) { saved[saved.length - 1].name = this.download; };
  window.history.replaceState(null, '', '#/');
});
function go(hash: string) {
  act(() => { window.location.hash = hash; window.dispatchEvent(new HashChangeEvent('hashchange')); });
}

test('the builder estimates pages, downloads Word, and opens the print layout', async () => {
  render(<Providers><App /></Providers>);
  openFolder(folderFiles(sample, 'manifest-export'));
  await screen.findByRole('table', { name: 'What was discovered' });
  fireEvent.click(screen.getByRole('link', { name: 'Build a report' }));
  go('#/report');
  expect(screen.getByRole('heading', { level: 1, name: 'Build a report' })).toBeTruthy();
  expect(screen.getByRole('status').textContent).toMatch(/About \d+ pages: 11 sections/);
  fireEvent.change(screen.getByLabelText('Servers to cover'), { target: { value: 'source:Physical or other cloud' } });
  fireEvent.click(screen.getByRole('button', { name: 'None' }));
  expect(screen.getByRole('button', { name: 'Download Word document' }).hasAttribute('disabled')).toBe(true);
  fireEvent.click(screen.getByRole('checkbox', { name: 'Servers' }));
  fireEvent.click(screen.getByRole('button', { name: 'Download Word document' }));
  expect(saved[0].name).toMatch(/^waypoint-inventory-report-iic-migrate-\d{4}-\d{2}-\d{2}\.docx$/);
  fireEvent.click(screen.getByRole('button', { name: 'Open print layout (PDF)' }));
  act(() => { window.dispatchEvent(new HashChangeEvent('hashchange')); });
  expect(window.location.hash).toMatch(/^#\/report\/print\?sections=servers&scope=source%3APhysical\+or\+other\+cloud&rows=200$/);
  const report = screen.getByRole('article');
  expect(within(report).getByRole('heading', { level: 1 }).textContent).toBe('Inventory report: iic-migrate');
  expect(within(report).getByText('Scope: Physical or other cloud servers')).toBeTruthy();
  const servers = within(report).getByRole('heading', { level: 2, name: 'Servers' }).closest('section')!;
  expect(within(servers).getAllByRole('row').length).toBe(1 + 1 + 20);
  expect(screen.getByRole('button', { name: 'Print or save as PDF' })).toBeTruthy();
  // Back to the builder keeps the choices, so a Word file made now matches the PDF.
  go(screen.getByRole('link', { name: 'Back to the report builder' }).getAttribute('href')!);
  expect((screen.getByLabelText('Servers to cover') as HTMLSelectElement).value).toBe('source:Physical or other cloud');
  expect((screen.getByRole('checkbox', { name: 'Servers' }) as HTMLInputElement).checked).toBe(true);
  expect((screen.getByRole('checkbox', { name: 'Summary' }) as HTMLInputElement).checked).toBe(false);
});

test('an all-servers report keeps unlinked databases, and the health part names unreadable datasets', async () => {
  const m = await buildModel({
    datasets: [{ name: 'Discovery_VMware_Machines' }, { name: 'Discovery_Sql_Databases' }, { name: 'Discovery_HyperV_Machines' }],
    load: async (name) => {
      if (name === 'Discovery_HyperV_Machines') throw new Error('damaged file');
      if (name === 'Discovery_Sql_Databases') return [{ id: '/d/1', properties: { databaseName: 'orphan', sqlServerName: 'NOPE', hostname: 'ghost' } }];
      return [{ id: '/a', properties: { displayName: 'A' } }];
    },
  });
  const doc = buildReport(m, null, { ...DEFAULT_OPTIONS, sections: ['databases', 'export-health'] });
  const dbTable = doc.sections[0].tables.find((t) => t.caption === 'SQL databases')!;
  expect(dbTable.rows.map((r) => r[0])).toEqual(['orphan']);
  expect(doc.sections[0].facts).toContainEqual(['SQL databases', '1']);
  const scoped = buildReport(m, null, { ...DEFAULT_OPTIONS, sections: ['databases'], scope: 'source:VMware' });
  expect(scoped.sections[0].tables.find((t) => t.caption === 'SQL databases')!.rows).toHaveLength(0);
  const health = doc.sections[1];
  expect(health.intro).toMatch(/could not be read/);
  expect(health.facts).toContainEqual(['Datasets Waypoint could not read', '1']);
  expect(health.tables[0].rows).toEqual([['Discovery_HyperV_Machines', 'damaged file']]);
});

test('a very long report needs a tick before it is made', async () => {
  const many = Array.from({ length: 8000 }, (_, i) => ({ id: `/m/${i}`, properties: { displayName: `server-${i}` } }));
  render(<Providers embedded={JSON.stringify({ meta: {}, manifest: { Project: 'big' }, summary: [], datasets: { Discovery_VMware_Machines: many } })}><App /></Providers>);
  go('#/report');
  await screen.findByRole('heading', { level: 1, name: 'Build a report' });
  fireEvent.change(screen.getByLabelText('Rows per table'), { target: { value: '0' } });
  const word = screen.getByRole('button', { name: 'Download Word document' });
  expect(screen.getByRole('status').textContent).toMatch(/About [\d,]+ pages/);
  expect(word.hasAttribute('disabled')).toBe(true);
  fireEvent.click(screen.getByRole('checkbox', { name: /This report is long/ }));
  expect(word.hasAttribute('disabled')).toBe(false);
});
