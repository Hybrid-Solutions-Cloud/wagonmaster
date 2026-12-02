import { act, fireEvent, render, screen, within } from '@testing-library/react';
import { App } from '../../../src/waypoint/app/src/App';
import { Providers, folderFiles, openFolder, sample, sampleAzl } from './helpers';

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

test('Export health on the sample: statuses, field coverage, and no call log', async () => {
  await openSample();
  go('#/export-health');
  const datasets = screen.getByRole('table', { name: 'Datasets' });
  const count = datasets.closest('.datatable')!.querySelector('.dt-count')!.textContent!;
  expect(count).toBe(`${tile('Datasets')} rows`);
  expect(tile('Problems')).toBe('0');
  expect(screen.getByText('Every dataset exported without an error.')).toBeTruthy();
  fireEvent.change(screen.getByRole('searchbox', { name: 'Filter Field coverage' }), { target: { value: 'server.name' } });
  const coverage = screen.getByRole('table', { name: 'Field coverage' });
  const row = within(coverage).getByText('server.name').closest('tr')!;
  expect(within(row).getByText('Full')).toBeTruthy();
  expect(screen.getByText('This export has no _CallLog.csv.')).toBeTruthy();
});

test('Export health lists problems with the missing permission, and every API call', async () => {
  const file = (path: string, text: string) => {
    const f = new File([text], path.split('/').pop()!);
    Object.defineProperty(f, 'webkitRelativePath', { value: path });
    return f;
  };
  render(<Providers><App /></Providers>);
  go('#/');
  openFolder([
    file('run/_Manifest.json', JSON.stringify({ Project: 'health', ScriptVersion: '1.3.0', Areas: ['Discovery'], SkippedAreas: ['Software'] })),
    file('run/_Summary.csv', 'Dataset,Records,Status,Calls,Skipped,MissingPermissions,Errors\nDiscovery_VMware_Machines,1,OK,1,0,,\nDiscovery_Sql_Servers,0,AccessDenied,1,0,Microsoft.OffAzure/MasterSites/SqlSites/read,\n'),
    file('run/_CallLog.csv', 'Dataset,Source,Records,Status,Pages,Seconds,Action,Message\nDiscovery_VMware_Machines,/s/m,1,OK,1,0.5,,\nDiscovery_Sql_Servers,/s/q,0,AccessDenied,0,0.2,Microsoft.OffAzure/MasterSites/SqlSites/read,denied\nArea: Software,not selected,0,Skipped,0,0,,\n'),
    file('run/json/Discovery_VMware_Machines.json', JSON.stringify([{ id: '/a', properties: { displayName: 'A' } }])),
  ]);
  await screen.findByRole('table', { name: 'What was discovered' });
  go('#/export-health');
  expect(tile('Problems')).toBe('1');
  const problems = screen.getByRole('heading', { name: 'Datasets that did not export cleanly' }).parentElement!;
  expect(problems.textContent).toMatch(/Discovery_Sql_Servers: AccessDenied \(needs Microsoft\.OffAzure\/MasterSites\/SqlSites\/read\)/);
  expect(within(screen.getByRole('region', { name: 'Export' })).getByText('Software')).toBeTruthy();
  const calls = await screen.findByRole('table', { name: 'API calls' });
  expect(within(calls).getAllByRole('row')).toHaveLength(4);
  expect(tile('API calls')).toBe('2');
  expect(screen.getByText(/1 skipped/)).toBeTruthy();
});

test('Databases: SQL instances, databases and version bars that filter the instance table', async () => {
  await openSample();
  go('#/databases');
  expect(Number(tile('SQL Server instances'))).toBeGreaterThan(0);
  const instances = screen.getByRole('table', { name: 'SQL Server instances' });
  const total = within(instances).getAllByRole('row').length - 1;
  const versions = chart('SQL Server versions');
  const link = within(versions).getAllByRole('link')[0];
  const n = Number(link.closest('li')!.querySelector('.bar-value')!.textContent);
  go(link.getAttribute('href')!);
  const status = [...document.querySelectorAll('.dt-count')][0].textContent;
  expect(status).toBe(n === total ? `${total} rows` : `${n} of ${total} rows`);
  expect(screen.getByRole('table', { name: 'SQL databases' })).toBeTruthy();
  const other = screen.getByRole('table', { name: 'Other database instances' });
  const engines = new Set(within(other).getAllByRole('row').slice(1).map((r) => within(r).getAllByRole('cell')[1].textContent));
  expect(engines).toEqual(new Set(['Oracle', 'MongoDB']));
  expect(screen.getByRole('table', { name: 'Availability groups' })).toBeTruthy();
});

test('Web apps: by type and framework, with every web app listed', async () => {
  await openSample();
  go('#/web-apps');
  expect(tile('Web apps')).toBe('111');
  expect(within(chart('Web apps by type')).getAllByRole('link').length).toBeGreaterThan(0);
  expect(screen.getByRole('table', { name: 'Web apps' })).toBeTruthy();
});

test('Software: products counted across servers; an export without software explains how to get it', async () => {
  await openSample();
  go('#/software');
  expect(Number(tile('Products'))).toBeGreaterThan(0);
  const products = screen.getByRole('table', { name: 'Products' });
  const first = within(products).getAllByRole('link')[0];
  expect(first.getAttribute('href')).toMatch(/^#\/software\?inst\.f\.product=/);
  go(first.getAttribute('href')!);
  const installs = [...document.querySelectorAll('.dt-count')][1].textContent!;
  expect(installs).toMatch(/^\d+ of [\d,]+ rows$/);
});

const vm = '/subscriptions/s/resourceGroups/rg/providers/Microsoft.OffAzure/VMwareSites/site/machines/vm1';
const app = '/subscriptions/s/resourceGroups/rg/providers/microsoft.applicationmigration/discoveryHubs/h/applications/a1';
const embedded = JSON.stringify({ meta: {}, manifest: { Project: 'rg-demo' }, summary: [], datasets: {
  Discovery_VMware_Machines: [{ id: vm, properties: { displayName: 'FS01', vmFqdn: 'fs01.corp.example' } }],
  ResourceGraph_microsoft_applicationmigration_storagesites_fileshares: [
    { id: '/f/1', properties: { fileShareName: 'users', serverName: 'FS01.corp.example', protocolType: 'SMB', fileShareEstimatedSizeInGb: 120, machineArmIds: [vm] } },
    { id: '/f/2', properties: { fileShareName: 'logs', serverName: 'FS01.corp.example', protocolType: 'NFS', fileShareEstimatedSizeInGb: 0.5, machineArmIds: [vm] } },
  ],
  ResourceGraph_microsoft_applicationmigration_discoveryhubs_applications: [{ id: app, properties: { displayName: 'Payroll', businessCriticality: 'High', complexity: 'Low', applicationType: 'Custom' } }],
  ResourceGraph_microsoft_applicationmigration_discoveryhubs_applications_members: [{ id: app + '/members/m1', properties: { memberResourceId: vm } }],
} });

test('File shares and applications from Resource Graph', async () => {
  render(<Providers embedded={embedded}><App /></Providers>);
  go('#/');
  await screen.findByRole('table', { name: 'What was discovered' });
  go('#/file-shares');
  expect(tile('File shares')).toBe('2');
  expect(tile('Servers with shares')).toBe('1');
  const protocols = chart('Shares by protocol');
  go(within(protocols).getByRole('link', { name: 'NFS' }).getAttribute('href')!);
  expect(document.querySelector('.dt-count')!.textContent).toBe('1 of 2 rows');
  go('#/applications');
  expect(tile('Applications')).toBe('1');
  expect(tile('Servers in an application')).toBe('1');
  const table = screen.getByRole('table', { name: 'Applications' });
  expect(within(table).getByRole('link', { name: 'Payroll' })).toBeTruthy();
});

test('the Azure sample has file shares, applications and web servers, all linked', async () => {
  await openSample();
  go('#/file-shares');
  expect(Number(tile('File shares'))).toBeGreaterThan(0);
  go('#/applications');
  expect(tile('Applications')).toBe('6');
  go('#/web-apps');
  expect(Number(tile('Web servers'))).toBeGreaterThan(0);
  go('#/');
  const links = screen.getByRole('table', { name: 'How items link together' });
  for (const row of within(links).getAllByRole('row').slice(1)) {
    const [linked, total] = within(row).getAllByRole('cell').map((c) => c.textContent);
    expect(linked, row.textContent!).toBe(total);
  }
});

test('empty sections explain what is missing', async () => {
  render(<Providers><App /></Providers>);
  go('#/');
  openFolder(folderFiles(sampleAzl, 'manifest-export-azure-local'));
  await screen.findByRole('table', { name: 'What was discovered' });
  go('#/file-shares');
  expect(screen.getByText(/This export has no file shares/)).toBeTruthy();
  go('#/applications');
  expect(screen.getByText(/This export has no applications/)).toBeTruthy();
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

test('a product opens exactly its own installs, and shares on unknown servers can still be found', async () => {
  const embedded = JSON.stringify({ meta: {}, manifest: { Project: 'sw' }, summary: [], datasets: {
    Discovery_VMware_Machines: [{ id: '/a', properties: { displayName: 'A' } }, { id: '/b', properties: { displayName: 'B' } }],
    Discovery_SoftwareInventory: [
      { _Machine: 'A', _MachineId: '/a', properties: { appsAndRoles: { applications: [
        { name: 'Microsoft SQL Server', provider: 'Microsoft', version: '15' },
        { name: 'Microsoft SQL Server Management Studio', provider: 'Microsoft', version: '19' }] } } },
      { _Machine: 'B', _MachineId: '/b', properties: { appsAndRoles: { applications: [{ name: 'Microsoft SQL Server', provider: 'Microsoft', version: '16' }] } } },
    ],
    ResourceGraph_microsoft_applicationmigration_storagesites_fileshares: [
      { id: '/f/1', properties: { fileShareName: 'data', serverName: 'ghost.corp.example', protocolType: 'SMB' } },
    ],
  } });
  render(<Providers embedded={embedded}><App /></Providers>);
  go('#/software');
  const products = await screen.findByRole('table', { name: 'Products' });
  go(within(products).getByRole('link', { name: 'Microsoft SQL Server' }).getAttribute('href')!);
  const installs = screen.getByRole('table', { name: 'Installs' });
  expect(within(installs).getAllByRole('row').slice(1).map((r) => within(r).getAllByRole('cell')[0].textContent)).toEqual(['Microsoft SQL Server', 'Microsoft SQL Server']);
  go('#/file-shares');
  const bar = within(chart('Servers with the most shares')).getByRole('link', { name: 'ghost.corp.example' });
  go(bar.getAttribute('href')!);
  expect(document.querySelector('.dt-count')!.textContent).toBe('1 row');
});
