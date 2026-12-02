import { act, render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { App as Bare } from '../../../src/waypoint/app/src/App';
import { ExportProvider } from '../../../src/waypoint/app/src/data/ExportContext';

function App() { return <ExportProvider><Bare /></ExportProvider>; }
import { SECTIONS } from '../../../src/waypoint/app/src/sections';
import { parseHash, toHash } from '../../../src/waypoint/app/src/router';

(globalThis as Record<string, unknown>).__WAYPOINT_VERSION__ = 'test';

function go(hash: string) {
  act(() => {
    window.location.hash = hash;
    window.dispatchEvent(new HashChangeEvent('hashchange'));
  });
}

beforeEach(() => {
  window.location.hash = '';
  document.documentElement.removeAttribute('data-theme');
  try { window.localStorage.clear(); } catch { /* storage unavailable */ }
});

test('start page explains the report and lists every section', () => {
  render(<App />);
  expect(screen.getByRole('heading', { level: 1, name: 'Inventory report' })).toBeTruthy();
  expect(screen.getByRole('heading', { level: 2, name: 'Open an export' })).toBeTruthy();
  const nav = screen.getByRole('navigation', { name: 'Report sections' });
  const links = within(nav).getAllByRole('link').map((a) => a.textContent);
  expect(links).toEqual(SECTIONS.map((s) => s.title));
});

test('every section has its own address, marks the menu and moves focus', () => {
  render(<App />);
  for (const s of SECTIONS) {
    go(toHash([s.id]));
    expect(screen.getByRole('heading', { level: 1 }).textContent).toBe(s.title);
    const current = within(screen.getByRole('navigation')).getByRole('link', { current: 'page' });
    expect(current.textContent).toBe(s.title);
    expect(document.activeElement?.id).toBe('main');
    expect(document.title).toBe(`${s.title} · Wagonmaster Waypoint`);
  }
});

test('an unknown address shows not found, and its text is not treated as markup', () => {
  render(<App />);
  go('#/<img src=x onerror=alert(1)>');
  expect(screen.getByRole('heading', { level: 1, name: 'Page not found' })).toBeTruthy();
  expect(document.querySelector('main img')).toBeNull();
});

test('theme choice applies and is remembered', async () => {
  const user = userEvent.setup();
  render(<App />);
  await user.selectOptions(screen.getByLabelText(/Theme/), 'dark');
  expect(document.documentElement.getAttribute('data-theme')).toBe('dark');
  expect(window.localStorage.getItem('wagonmaster-waypoint-theme')).toBe('dark');
  await user.selectOptions(screen.getByLabelText(/Theme/), 'system');
  expect(document.documentElement.hasAttribute('data-theme')).toBe(false);
});

test('a malformed address shows not found instead of crashing, on load and on change', () => {
  window.location.hash = '#/%';
  render(<App />);
  expect(screen.getByRole('heading', { level: 1, name: 'Page not found' })).toBeTruthy();
  go('#/%E0%A4%A');
  expect(screen.getByRole('heading', { level: 1, name: 'Page not found' })).toBeTruthy();
  expect(parseHash('#/servers/%')).toEqual(['servers', '%']);
});

test('hash routes round trip, including characters that need encoding', () => {
  expect(parseHash(toHash(['servers', 'web 01/a']))).toEqual(['servers', 'web 01/a']);
  expect(parseHash('')).toEqual([]);
  expect(parseHash('#/')).toEqual([]);
});
