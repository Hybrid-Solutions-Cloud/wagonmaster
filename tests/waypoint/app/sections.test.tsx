import { act, render, screen, within } from '@testing-library/react';
import { App } from '../../../src/waypoint/app/src/App';
import { Providers, folderFiles, openFolder, sample } from './helpers';

function go(hash: string) {
  act(() => {
    window.location.hash = hash;
    window.dispatchEvent(new HashChangeEvent('hashchange'));
  });
}
function tile(label: string) {
  const el = [...document.querySelectorAll('.tile')].find((t) => t.querySelector('.tile-label')?.textContent === label);
  return el?.querySelector('.tile-value')?.textContent ?? null;
}
function chart(title: string) {
  return screen.getByRole('region', { name: title });
}

beforeAll(() => { window.history.replaceState(null, '', '#/'); });

async function openSample() {
  render(<Providers><App /></Providers>);
  go('#/');
  openFolder(folderFiles(sample, 'manifest-export'));
  await screen.findByRole('table', { name: 'What was discovered' });
}

test('Summary: totals, and bars that open the filtered servers list', async () => {
  await openSample();
  go('#/summary');
  expect(tile('Servers')).toBe('240');
  expect(tile('SQL Server instances')).toMatch(/^\d+$/);
  const bySource = chart('Servers by source');
  const vmware = within(bySource).getByRole('link', { name: 'VMware' });
  expect(vmware.getAttribute('href')).toBe('#/servers?servers.f.source=VMware');
  go(vmware.getAttribute('href')!);
  expect(screen.getByRole('heading', { level: 1, name: 'Servers' })).toBeTruthy();
  expect(screen.getByRole('status').textContent).toBe('160 of 240 rows');
});

test('Servers: every server, sortable, filters only for shown columns', async () => {
  await openSample();
  go('#/servers');
  expect(screen.getByRole('status').textContent).toBe('240 rows');
  expect(screen.getByRole('combobox', { name: /Source/ })).toBeTruthy();
  expect(screen.queryByRole('combobox', { name: /Site/ })).toBeNull();
  expect(screen.getByRole('columnheader', { name: /Server/ }).getAttribute('aria-sort')).toBe('ascending');
});

test('Estate: kinds counted, every vCenter server and Hyper-V host listed with its servers', async () => {
  await openSample();
  go('#/estate');
  expect(tile('vCenter Servers')).toBe('1');
  expect(tile('Hyper-V hosts')).toBe('4');
  const table = screen.getByRole('table', { name: 'Estate' });
  expect(within(table).getAllByRole('row').length).toBeGreaterThan(5);
});

test('Operating systems: versions with counts, support tiles link to the servers behind them', async () => {
  await openSample();
  go('#/operating-systems');
  const table = screen.getByRole('table', { name: 'Operating systems' });
  const rows = within(table).getAllByRole('row').slice(1);
  const total = rows.reduce((t, r) => t + Number(within(r).getAllByRole('cell')[2].textContent!.replace(/,/g, '')), 0);
  expect(total).toBe(240);
  const out = tile('Out of support')!;
  expect(Number(out)).toBeGreaterThan(0);
  const link = [...document.querySelectorAll<HTMLAnchorElement>('a.tile')].find((a) => a.textContent?.startsWith('Out of support'))!;
  go(link.getAttribute('href')!);
  expect(screen.getByRole('status').textContent).toBe(`${out} of 240 rows`);
});

test('Compute and storage: totals match the servers, distributions add up, groups by site and host', async () => {
  await openSample();
  go('#/compute-storage');
  expect(tile('Cores')).toBe('1,444');
  const byCores = chart('Servers by cores');
  const sum = within(byCores).getAllByRole('listitem').reduce((t, li) => t + Number(li.querySelector('.bar-value')!.textContent!.replace(/,/g, '')), 0);
  expect(sum).toBe(240);
  expect(screen.getByRole('table', { name: 'Compute and storage by site' })).toBeTruthy();
  const hosts = screen.getByRole('table', { name: 'Compute and storage by host' });
  const firstHost = within(hosts).getAllByRole('link')[0];
  expect(firstHost.getAttribute('href')).toMatch(/^#\/servers\?servers\.f\.host=/);
});

test('sections that are not built yet still say which issue builds them', async () => {
  await openSample();
  go('#/databases');
  expect(screen.getByRole('status').textContent).toMatch(/issue #76/);
});

test('a dataset that could not be read is flagged on every section, not only the start page', async () => {
  const embedded = JSON.stringify({ meta: {}, manifest: { Project: 'broken' }, summary: [], datasets: {
    Discovery_VMware_Machines: [{ id: '/a', properties: { displayName: 'A' } }],
    Discovery_HyperV_Machines: { not: 'a list' },
  } });
  render(<Providers embedded={embedded}><App /></Providers>);
  go('#/summary');
  const alert = await screen.findByRole('alert');
  expect(alert.textContent).toMatch(/may be incomplete.*Discovery_HyperV_Machines/);
  expect(tile('Servers')).toBe('1');
});
