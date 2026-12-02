import { act, fireEvent, render, screen, within } from '@testing-library/react';
import { crc32, fileName, guardFormula, sheetName, toCsv, toJsonRows, toXlsx, type Sheet } from '../../../src/waypoint/app/src/export/writers';
import { readZipEntries, readZipEntryText } from '../../../src/waypoint/app/src/data/zip';
import { App } from '../../../src/waypoint/app/src/App';
import { Providers, folderFiles, openFolder, sample } from './helpers';

const sheet: Sheet = {
  name: 'Servers: all/now',
  columns: ['Server', 'Cores', 'Note'],
  rows: [['web-01', 4, '=HYPERLINK("x")'], ['db, "main"', 16, 'line1\nline2'], ['<b>&', null, '@sum']],
};

test('CSV: byte order mark, quoting, and the formula guard on text only', () => {
  const csv = toCsv(sheet);
  expect(csv.startsWith('﻿Server,Cores,Note\r\n')).toBe(true);
  expect(csv).toContain(`web-01,4,"'=HYPERLINK(""x"")"`);
  expect(csv).toContain('"db, ""main""",16,"line1\nline2"');
  expect(csv).toContain("<b>&,,'@sum");
  expect(guardFormula('-5')).toBe("'-5");
  expect(guardFormula('plain')).toBe('plain');
});

test('JSON rows keep numbers as numbers and blanks as null', () => {
  expect(toJsonRows(sheet)[0]).toEqual({ Server: 'web-01', Cores: 4, Note: '=HYPERLINK("x")' });
  expect(toJsonRows(sheet)[2].Cores).toBeNull();
});

test('Excel: a valid zip with the workbook parts, escaped text, numbers and a bold frozen header', async () => {
  const bytes = toXlsx(sheet);
  const blob = new Blob([bytes]);
  const entries = await readZipEntries(blob);
  expect(entries.map((e) => e.path).sort()).toEqual(['[Content_Types].xml', '_rels/.rels', 'xl/_rels/workbook.xml.rels', 'xl/styles.xml', 'xl/workbook.xml', 'xl/worksheets/sheet1.xml'].sort());
  const text = async (p: string) => readZipEntryText(blob, entries.find((e) => e.path === p)!);
  const xml = await text('xl/worksheets/sheet1.xml');
  expect(xml).toContain('<dimension ref="A1:C4"/>');
  expect(xml).toContain('<c r="A1" t="inlineStr" s="1"><is><t xml:space="preserve">Server</t></is></c>');
  expect(xml).toContain('<c r="B2"><v>4</v></c>');
  expect(xml).toContain('&lt;b&gt;&amp;');
  expect(xml).toContain('state="frozen"');
  expect(xml).not.toContain('<c r="B4"');
  expect(await text('xl/workbook.xml')).toContain('<sheet name="Servers  all now"');
  const parsed = new DOMParser().parseFromString(xml, 'application/xml');
  expect(parsed.getElementsByTagName('parsererror')).toHaveLength(0);
});

test('helpers: CRC-32, sheet names, file names', () => {
  expect(crc32(new TextEncoder().encode('123456789')).toString(16)).toBe('cbf43926');
  expect(sheetName('a'.repeat(40))).toHaveLength(31);
  expect(sheetName('[]')).toBe('Sheet');
  expect(fileName('SQL Server instances', 'csv', new Date('2026-12-01T10:00:00Z'))).toBe('waypoint-sql-server-instances-2026-12-01.csv');
});

// Downloads in the app: capture what would be saved.
let saved: { name: string; blob: Blob }[] = [];
beforeEach(() => {
  saved = [];
  let n = 0;
  (URL as unknown as { createObjectURL: (b: Blob) => string }).createObjectURL = (b: Blob) => { saved.push({ name: '', blob: b }); return `blob:test/${n++}`; };
  (URL as unknown as { revokeObjectURL: () => void }).revokeObjectURL = () => {};
  HTMLAnchorElement.prototype.click = function (this: HTMLAnchorElement) { saved[saved.length - 1].name = this.download; };
  window.history.replaceState(null, '', '#/');
});
function go(hash: string) {
  act(() => { window.location.hash = hash; window.dispatchEvent(new HashChangeEvent('hashchange')); });
}

test('a table downloads exactly its filtered rows and shown columns', async () => {
  render(<Providers><App /></Providers>);
  openFolder(folderFiles(sample, 'manifest-export'));
  await screen.findByRole('table', { name: 'What was discovered' });
  go('#/servers?servers.f.source=Hyper-V');
  const menu = screen.getByRole('group', { name: 'Download Servers' });
  expect(within(menu).getByText('The 60 filtered rows, shown columns, in this order.')).toBeTruthy();
  fireEvent.click(within(menu).getByRole('button', { name: 'CSV' }));
  expect(saved[0].name).toMatch(/^waypoint-servers-\d{4}-\d{2}-\d{2}\.csv$/);
  // Blob.text() drops the byte order mark, so check the raw bytes for it.
  expect([...new Uint8Array(await saved[0].blob.arrayBuffer()).slice(0, 3)]).toEqual([0xef, 0xbb, 0xbf]);
  const lines = (await saved[0].blob.text()).trim().split('\r\n');
  expect(lines[0]).toBe('Server,Source,Operating system,Support,Cores,Memory GB,Disk GB,IP addresses,Power');
  expect(lines).toHaveLength(61);
  expect(lines.slice(1).every((l) => l.split(',')[1] === 'Hyper-V')).toBe(true);
  fireEvent.click(within(menu).getByRole('button', { name: 'JSON' }));
  const json = JSON.parse(await saved[1].blob.text());
  expect(json).toHaveLength(60);
  expect(typeof json[0].Cores).toBe('number');
  fireEvent.click(within(menu).getByRole('button', { name: 'Excel' }));
  expect(saved[2].name).toMatch(/\.xlsx$/);
  expect((await readZipEntries(saved[2].blob)).length).toBe(6);
});

test('a detail page downloads the item, its links as references, and its raw record', async () => {
  render(<Providers><App /></Providers>);
  openFolder(folderFiles(sample, 'manifest-export'));
  await screen.findByRole('table', { name: 'What was discovered' });
  go('#/search?q=iic-sql');
  const servers = screen.getByRole('heading', { level: 2, name: /^Servers/ }).parentElement!;
  go(within(servers).getAllByRole('link')[0].getAttribute('href')!);
  fireEvent.click(screen.getByRole('button', { name: 'Download as JSON' }));
  expect(saved[0].name).toMatch(/^waypoint-server-iic-sql-/);
  const item = JSON.parse(await saved[0].blob.text());
  expect(item.itemType).toBe('server');
  expect(item.sqlInstances[0]).toEqual(expect.objectContaining({ itemType: 'sql-instance', key: expect.any(String), name: expect.any(String) }));
  expect(item.sqlInstances[0].databases).toBeUndefined();
  expect(item.record.id).toBe(item.id);
  expect(Array.isArray(item.disks)).toBe(true);
  // A short table on a detail page (Disks) can be downloaded too.
  const disks = screen.getByRole('group', { name: 'Download Disks' });
  fireEvent.click(within(disks).getByRole('button', { name: 'CSV' }));
  expect(saved[1].name).toMatch(/^waypoint-disks-/);
  expect((await saved[1].blob.text()).split('\r\n')[0]).toBe('Disk,Size GB,Provisioning,Path');
});

test('an item whose own fields include type keeps it next to itemType', async () => {
  render(<Providers><App /></Providers>);
  openFolder(folderFiles(sample, 'manifest-export'));
  await screen.findByRole('table', { name: 'What was discovered' });
  go('#/web-apps');
  const table = screen.getByRole('table', { name: 'Web apps' });
  go(within(table).getAllByRole('link')[0].getAttribute('href')!);
  fireEvent.click(screen.getByRole('button', { name: 'Download as JSON' }));
  const item = JSON.parse(await saved[0].blob.text());
  expect(item.itemType).toBe('web-app');
  expect(['IIS', 'Tomcat']).toContain(item.type);
});
