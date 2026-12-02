import { act, fireEvent, render, screen, within } from '@testing-library/react';
import { DataTable, type Column } from '../../../src/waypoint/app/src/components/DataTable';

interface Row { id: string; name: string; os: string; cores: number | null }

const rows: Row[] = [
  { id: '1', name: 'web-02', os: 'Windows', cores: 4 },
  { id: '2', name: 'web-10', os: 'Linux', cores: 16 },
  { id: '3', name: 'db-01', os: 'Windows', cores: 8 },
  { id: '4', name: 'app-01', os: '', cores: null },
];
const columns: Column<Row>[] = [
  { id: 'name', label: 'Name', value: (r) => r.name },
  { id: 'os', label: 'OS', value: (r) => r.os, facet: true },
  { id: 'cores', label: 'Cores', value: (r) => r.cores, numeric: true },
  { id: 'id', label: 'Id', value: (r) => r.id, hidden: true },
];

function names() {
  return within(screen.getByRole('table')).getAllByRole('row').slice(1).map((r) => within(r).getAllByRole('cell')[0].textContent);
}

beforeEach(() => { window.history.replaceState(null, '', '#/servers'); });

test('sorts by a column: ascending, descending, then off, with empty values last', () => {
  render(<DataTable rows={rows} columns={columns} rowKey={(r) => r.id} caption="Servers" />);
  const header = screen.getByRole('columnheader', { name: /Cores/ });
  fireEvent.click(within(header).getByRole('button'));
  expect(header.getAttribute('aria-sort')).toBe('ascending');
  expect(names()).toEqual(['web-02', 'db-01', 'web-10', 'app-01']);
  fireEvent.click(within(header).getByRole('button'));
  expect(header.getAttribute('aria-sort')).toBe('descending');
  expect(names()).toEqual(['web-10', 'db-01', 'web-02', 'app-01']);
  fireEvent.click(within(header).getByRole('button'));
  expect(header.getAttribute('aria-sort')).toBe('none');
  fireEvent.click(within(screen.getByRole('columnheader', { name: /Name/ })).getByRole('button'));
  expect(names()).toEqual(['app-01', 'db-01', 'web-02', 'web-10']);
});

test('text filter matches every word, a value filter narrows by column, blanks included', () => {
  render(<DataTable rows={rows} columns={columns} rowKey={(r) => r.id} caption="Servers" />);
  fireEvent.change(screen.getByRole('searchbox', { name: 'Filter Servers' }), { target: { value: 'web windows' } });
  expect(names()).toEqual(['web-02']);
  expect(screen.getByRole('status').textContent).toBe('1 of 4 rows');
  fireEvent.change(screen.getByRole('searchbox'), { target: { value: '' } });
  const facet = screen.getByRole('combobox', { name: /OS/ });
  expect([...(facet as HTMLSelectElement).options].map((o) => o.textContent)).toEqual(['All', 'Windows (2)', '(blank) (1)', 'Linux (1)']);
  fireEvent.change(facet, { target: { value: '(blank)' } });
  expect(names()).toEqual(['app-01']);
  fireEvent.change(facet, { target: { value: 'Windows' } });
  expect(names().sort()).toEqual(['db-01', 'web-02']);
});

test('the column chooser shows hidden columns and hides visible ones', () => {
  render(<DataTable rows={rows} columns={columns} rowKey={(r) => r.id} caption="Servers" />);
  expect(screen.queryByRole('columnheader', { name: /Id/ })).toBeNull();
  fireEvent.click(screen.getByRole('checkbox', { name: 'Id' }));
  expect(screen.getByRole('columnheader', { name: /Id/ })).toBeTruthy();
  fireEvent.click(screen.getByRole('checkbox', { name: 'OS' }));
  expect(screen.queryByRole('columnheader', { name: /^OS/ })).toBeNull();
});

test('with a stateKey, filters live in the address and come back on load', () => {
  const { unmount } = render(<DataTable rows={rows} columns={columns} rowKey={(r) => r.id} caption="Servers" stateKey="s" />);
  fireEvent.change(screen.getByRole('searchbox'), { target: { value: 'web' } });
  fireEvent.click(within(screen.getByRole('columnheader', { name: /Cores/ })).getByRole('button'));
  fireEvent.change(screen.getByRole('combobox', { name: /OS/ }), { target: { value: 'Linux' } });
  expect(window.location.hash).toBe('#/servers?s.q=web&s.sort=cores%3Aasc&s.f.os=Linux');
  unmount();
  render(<DataTable rows={rows} columns={columns} rowKey={(r) => r.id} caption="Servers" stateKey="s" />);
  expect((screen.getByRole('searchbox') as HTMLInputElement).value).toBe('web');
  expect(names()).toEqual(['web-10']);
});

test('30,000 rows: only the rows in view are in the page, and scrolling moves the window', () => {
  const many = Array.from({ length: 30000 }, (_, i) => ({ id: String(i), name: `server-${String(i).padStart(5, '0')}`, os: i % 2 ? 'Linux' : 'Windows', cores: i % 64 }));
  render(<DataTable rows={many} columns={columns} rowKey={(r) => r.id} caption="Servers" height={600} />);
  const table = screen.getByRole('table');
  expect(table.getAttribute('aria-rowcount')).toBe('30001');
  const rendered = names();
  expect(rendered.length).toBeLessThan(60);
  expect(rendered[0]).toBe('server-00000');
  const scroller = table.parentElement!;
  act(() => { scroller.scrollTop = 34 * 15000; fireEvent.scroll(scroller); });
  expect(names()).toContain('server-15000');
  expect(screen.getByRole('status').textContent).toBe('30,000 rows');
});

test('values are text: markup in data is shown, never run', () => {
  const evil = [{ id: 'x', name: '<img src=x onerror=alert(1)>', os: 'Windows', cores: 1 }];
  render(<DataTable rows={evil} columns={columns} rowKey={(r) => r.id} caption="Servers" />);
  expect(screen.getByText('<img src=x onerror=alert(1)>')).toBeTruthy();
  expect(document.querySelector('table img')).toBeNull();
});
