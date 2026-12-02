import { readFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';
import { render, screen, waitFor, within, fireEvent } from '@testing-library/react';
import { App } from '../../../src/waypoint/app/src/App';
import { Providers as ExportProvider, folderFiles, openFolder, repo, sample } from './helpers';


beforeEach(() => { window.location.hash = ''; });

test('opening the sample export folder shows the project and its datasets', async () => {
  render(<ExportProvider><App /></ExportProvider>);
  openFolder(folderFiles(sample, 'manifest-export'));
  await screen.findByRole('heading', { level: 2, name: 'Export' });
  expect(screen.getByText('iic-migrate', { selector: 'dd' })).toBeTruthy();
  expect(screen.getByText('iic-migrate', { selector: '.project' })).toBeTruthy();
  expect(screen.getByText(/fictional sample data/)).toBeTruthy();
  const inventory = await screen.findByRole('table', { name: 'What was discovered' });
  expect(within(inventory).getByRole('row', { name: /^Servers 240$/ })).toBeTruthy();
  expect(within(inventory).getByRole('row', { name: /^Hyper-V hosts 4$/ })).toBeTruthy();
  const table = screen.getByRole('table', { name: 'Datasets in the export' });
  const rows = within(table).getAllByRole('row').slice(1);
  expect(rows).toHaveLength(readdirSync(join(sample, 'json')).length);
  fireEvent.click(within(table).getByRole('button', { name: 'Load Discovery_VMware_Machines' }));
  const expected = JSON.parse(readFileSync(join(sample, 'json', 'Discovery_VMware_Machines.json'), 'utf8').replace(/^\uFEFF/, '')).length;
  await within(table).findByText(`${expected.toLocaleString('en-US')} records read`);
  fireEvent.click(screen.getByRole('button', { name: 'Close export' }));
  expect(screen.getByRole('heading', { level: 2, name: 'Open an export' })).toBeTruthy();
});

test('a parent folder with two runs asks which one to open', async () => {
  render(<ExportProvider><App /></ExportProvider>);
  const azl = join(repo, 'samples', 'manifest-export-azure-local');
  openFolder([...folderFiles(sample, 'exports/run-a'), ...folderFiles(azl, 'exports/run-b')]);
  const chooser = await screen.findByRole('heading', { name: /2 exports found in exports/ });
  expect(chooser).toBeTruthy();
  fireEvent.click(screen.getByRole('button', { name: 'exports/run-b' }));
  await screen.findByRole('heading', { level: 2, name: 'Export' });
  expect(screen.getByText('iic-azurelocal-migrate', { selector: 'dd' })).toBeTruthy();
});

test('a folder with no export explains what to open', async () => {
  render(<ExportProvider><App /></ExportProvider>);
  const f = new File(['hello'], 'notes.txt');
  Object.defineProperty(f, 'webkitRelativePath', { value: 'stuff/notes.txt' });
  openFolder([f]);
  const alert = await screen.findByRole('alert');
  expect(alert.textContent).toMatch(/No Wagonmaster Manifest export found in stuff/);
});

test('embedded data opens without asking, and values stay text', async () => {
  const data = { meta: {}, manifest: { Project: '<img src=x onerror=alert(1)>' }, summary: [], datasets: { A: [{ id: 1 }] } };
  render(<ExportProvider embedded={JSON.stringify(data)}><App /></ExportProvider>);
  await waitFor(() => expect(screen.getByRole('heading', { level: 2, name: 'Export' })).toBeTruthy());
  expect(screen.getByText('<img src=x onerror=alert(1)>', { selector: 'dd' })).toBeTruthy();
  expect(document.querySelector('img')).toBeNull();
  expect(screen.queryByRole('button', { name: 'Close export' })).toBeNull();
});

test('broken embedded data shows an error instead of a blank page', () => {
  render(<ExportProvider embedded="{not json"><App /></ExportProvider>);
  expect(screen.getByRole('alert').textContent).toMatch(/embedded in this report could not be read/);
});

test('a slow failure from an earlier attempt does not replace the export opened after it', async () => {
  render(<ExportProvider><App /></ExportProvider>);
  // A "zip" whose bytes arrive late and are not a zip at all.
  const slow = new File(['x'], 'slow.zip');
  Object.defineProperty(slow, 'slice', { value: () => ({ arrayBuffer: () => new Promise((r) => setTimeout(() => r(new ArrayBuffer(64)), 80)) }) });
  fireEvent.change(screen.getByLabelText('Export zip file'), { target: { files: [slow] } });
  openFolder(folderFiles(sample, 'manifest-export'));
  await screen.findByRole('heading', { level: 2, name: 'Export' });
  await new Promise((r) => setTimeout(r, 150));
  expect(screen.queryByRole('alert')).toBeNull();
  expect(screen.getByRole('heading', { level: 2, name: 'Export' })).toBeTruthy();
});
