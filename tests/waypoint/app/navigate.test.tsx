import { act, fireEvent, render, screen, within } from '@testing-library/react';
import { App } from '../../../src/waypoint/app/src/App';
import { buildSearchIndex, search } from '../../../src/waypoint/app/src/model/registry';
import { buildModel } from '../../../src/waypoint/app/src/model/build';
import { Providers, folderFiles, openFolder, sample } from './helpers';

function go(hash: string) {
  act(() => {
    window.location.hash = hash;
    window.dispatchEvent(new HashChangeEvent('hashchange'));
  });
}

async function openSample() {
  render(<Providers><App /></Providers>);
  openFolder(folderFiles(sample, 'manifest-export'));
  await screen.findByRole('table', { name: 'What was discovered' });
}

beforeEach(() => { window.history.replaceState(null, '', '#/'); });

test('search: every word must match, exact names first', async () => {
  const m = await buildModel({ datasets: [{ name: 'Discovery_VMware_Machines' }], load: async () => [
    { id: '/a', properties: { displayName: 'web-01-old', vmFqdn: 'web-01-old.corp' } },
    { id: '/b', properties: { displayName: 'web-01', vmFqdn: 'web-01.corp', networkAdapters: [{ ipAddressList: ['10.0.0.5'] }] } },
    { id: '/c', properties: { displayName: 'db-01' } },
  ] });
  const index = buildSearchIndex(m);
  expect(search(index, 'web-01').map((r) => r.item.name)).toEqual(['web-01', 'web-01-old']);
  expect(search(index, '10.0.0.5').map((r) => r.item.name)).toEqual(['web-01']);
  expect(search(index, 'web db')).toEqual([]);
  expect(search(index, '  ')).toEqual([]);
});

test('header search opens results; a result opens the detail page with its links both ways', async () => {
  await openSample();
  const box = screen.getByRole('searchbox', { name: 'Search the inventory' });
  fireEvent.change(box, { target: { value: 'sql' } });
  fireEvent.submit(box.closest('form')!);
  act(() => { window.dispatchEvent(new HashChangeEvent('hashchange')); });
  expect(window.location.hash).toBe('#/search?q=sql');
  expect(screen.getByRole('heading', { level: 1, name: 'Search' })).toBeTruthy();
  expect(screen.getByRole('status').textContent).toMatch(/^\d+ results for “sql”$/);
  const servers = screen.getByRole('heading', { level: 2, name: /^Servers/ }).parentElement!;
  const first = within(servers).getAllByRole('link')[0];
  go(first.getAttribute('href')!);

  // Server detail page
  expect(screen.getByText('Server', { selector: '.kind' })).toBeTruthy();
  const serverName = screen.getByRole('heading', { level: 1 }).textContent!;
  expect(screen.getByRole('heading', { level: 2, name: /^Disks/ })).toBeTruthy();
  const sqlSection = screen.getByRole('heading', { level: 2, name: /^SQL Server instances/ }).parentElement!;
  const instLink = within(sqlSection).getAllByRole('link')[0];
  go(instLink.getAttribute('href')!);

  // SQL instance page links back to its server
  expect(screen.getByText('SQL Server instance', { selector: '.kind' })).toBeTruthy();
  expect(screen.getByRole('link', { name: serverName })).toBeTruthy();
  expect(screen.getByRole('heading', { level: 2, name: /^Databases/ })).toBeTruthy();
  expect(screen.getByText(/^Full record from Discovery_Sql_Servers$/)).toBeTruthy();
  expect(document.activeElement?.id).toBe('main');
});

test('every item in the sample has a working detail page', async () => {
  await openSample();
  const links = new Set<string>();
  go('#/search?q=iic');
  for (const a of screen.getAllByRole('link')) { const h = a.getAttribute('href') ?? ''; if (h.startsWith('#/item/')) links.add(h); }
  expect(links.size).toBeGreaterThan(5);
  for (const h of links) {
    go(h);
    expect(screen.queryByRole('heading', { name: 'Item not found' }), h).toBeNull();
    expect(screen.getByRole('heading', { level: 1 }).textContent).not.toBe('');
  }
});

test('an unknown item, and an item before an export is open, explain themselves', async () => {
  render(<Providers><App /></Providers>);
  go('#/item/server/nope');
  expect(screen.getByText(/Open an export to see this item/)).toBeTruthy();
  go('#/');
  openFolder(folderFiles(sample, 'manifest-export'));
  await screen.findByRole('table', { name: 'What was discovered' });
  go('#/item/server/nope');
  expect(screen.getByRole('heading', { name: 'Item not found' })).toBeTruthy();
  go('#/item/not-a-type/x');
  expect(screen.getByRole('heading', { name: 'Item not found' })).toBeTruthy();
});

test('search finds items by the version and details it shows', async () => {
  const m = await buildModel({
    datasets: [{ name: 'Discovery_VMware_Machines' }, { name: 'Discovery_Sql_Servers' }],
    load: async (name) => name === 'Discovery_Sql_Servers'
      ? [{ id: '/i/1', properties: { sqlServerName: 'MSSQLSERVER', hostName: 'h1', version: 'SQL Server 2019' } }]
      : [{ id: '/a', properties: { displayName: 'h1' } }],
  });
  expect(search(buildSearchIndex(m), 'sql 2019').map((r) => r.type)).toEqual(['sql-instance']);
});

test('moving to another item starts its tables fresh', async () => {
  await openSample();
  go('#/search?q=iic-sql');
  const servers = screen.getByRole('heading', { level: 2, name: /^Servers/ }).parentElement!;
  const [a, b] = within(servers).getAllByRole('link');
  go(a.getAttribute('href')!);
  // Sort the first table (Disks) by size; every server page has it in the same position.
  const sizeHeader = () => screen.getAllByRole('columnheader', { name: /Size GB/ })[0];
  fireEvent.click(within(sizeHeader()).getByRole('button'));
  expect(sizeHeader().getAttribute('aria-sort')).toBe('ascending');
  go(b.getAttribute('href')!);
  expect(screen.getByRole('heading', { level: 1 }).textContent).toBe(b.textContent);
  expect(sizeHeader().getAttribute('aria-sort')).toBe('none');
});
