import { describe, expect, it, vi, beforeEach } from 'vitest';
import { act, fireEvent, render, renderHook, screen, waitFor, within } from '@testing-library/react';
import { filterRows, matchesSearch, optionsFrom, useTableFilter } from '../lib/tableFilter';

type Row = { name: string; cat: string | null; on: boolean; tags?: string[] };
const rows: Row[] = [
  { name: 'Café Royal', cat: 'Food', on: true },
  { name: 'Gift Shop', cat: 'Retail', on: false },
  { name: 'Birds of Prey', cat: null, on: true, tags: ['show', 'outdoor'] },
];
const opts = {
  search: (r: Row) => [r.name, r.cat],
  filters: [
    { key: 'cat', label: 'All', options: [], get: (r: Row) => r.cat },
    { key: 'on', label: 'Any', options: [], get: (r: Row) => (r.on ? 'yes' : 'no') },
    { key: 'tag', label: 'Any tag', options: [], get: (r: Row) => r.tags },
  ],
};

describe('search matching', () => {
  it('ignores case and accents', () => {
    expect(matchesSearch(['Café Royal'], 'cafe')).toBe(true);
    expect(matchesSearch(['Café Royal'], 'ROYAL')).toBe(true);
  });
  it('needs every word typed, in any order', () => {
    expect(matchesSearch(['Birds of Prey'], 'prey birds')).toBe(true);
    expect(matchesSearch(['Birds of Prey'], 'prey horses')).toBe(false);
  });
  it('matches everything when the box is empty or only spaces', () => {
    expect(matchesSearch(['x'], '   ')).toBe(true);
  });
  it('copes with missing values', () => {
    expect(matchesSearch([null, undefined, 'Gift'], 'gift')).toBe(true);
  });
});

describe('filterRows', () => {
  it('combines the search with every chosen filter', () => {
    expect(filterRows(rows, opts, '', { on: 'yes' }).map((r) => r.name)).toEqual(['Café Royal', 'Birds of Prey']);
    expect(filterRows(rows, opts, 'royal', { on: 'yes' }).map((r) => r.name)).toEqual(['Café Royal']);
    expect(filterRows(rows, opts, 'royal', { on: 'no' })).toEqual([]);
  });
  it('ignores a filter left on "All"', () => {
    expect(filterRows(rows, opts, '', { cat: '' })).toHaveLength(3);
  });
  it('matches a row with several values when any one fits', () => {
    expect(filterRows(rows, opts, '', { tag: 'outdoor' }).map((r) => r.name)).toEqual(['Birds of Prey']);
  });
});

describe('optionsFrom', () => {
  it('lists the values present once each, sorted, skipping blanks', () => {
    expect(optionsFrom(rows, (r) => r.cat)).toEqual([{ value: 'Food', label: 'Food' }, { value: 'Retail', label: 'Retail' }]);
  });
});

describe('useTableFilter', () => {
  beforeEach(() => sessionStorage.clear());

  it('filters, counts and clears', () => {
    const { result } = renderHook(() => useTableFilter('t1', rows, opts));
    expect(result.current.rows).toHaveLength(3);
    expect(result.current.active).toBe(false);
    act(() => result.current.setQuery('shop'));
    expect(result.current.rows.map((r) => r.name)).toEqual(['Gift Shop']);
    expect(result.current.active).toBe(true);
    act(() => result.current.clear());
    expect(result.current.rows).toHaveLength(3);
  });

  it('remembers the search when the person comes back to the list', async () => {
    const first = renderHook(() => useTableFilter('t2', rows, opts));
    act(() => { first.result.current.setQuery('birds'); first.result.current.setValue('on', 'yes'); });
    first.unmount();
    const again = renderHook(() => useTableFilter('t2', rows, opts));
    await waitFor(() => expect(again.result.current.query).toBe('birds'));
    expect(again.result.current.rows.map((r) => r.name)).toEqual(['Birds of Prey']);
  });

  it('keeps each table separate', async () => {
    const a = renderHook(() => useTableFilter('ta', rows, opts));
    act(() => a.result.current.setQuery('gift'));
    const b = renderHook(() => useTableFilter('tb', rows, opts));
    await waitFor(() => expect(b.result.current.rows).toHaveLength(3));
  });
});

// Real pages
vi.mock('next/navigation', () => ({ useRouter: () => ({ push: vi.fn() }), usePathname: () => '/' }));
const attraction = (id: string, name: string, category: string, active: boolean, poiId: string | null) => ({
  id, name, slug: id, category, tagline: null, synopsis: '', durationMins: 30, heroImage: null, images: [], wheelchairAccessible: true,
  hasAudioDescription: false, hasCaptioning: false, hasBSL: false, sensoryNotes: null, sortOrder: 0, active, poiId,
});
const staff = [
  { id: 's1', name: 'Ann Ops', email: 'ann@k.com', role: 'OPS', active: true, createdAt: '' },
  { id: 's2', name: 'Bob Food', email: 'bob@k.com', role: 'FNB', active: true, createdAt: '' },
  { id: 's3', name: 'Cat Ops', email: 'cat@k.com', role: 'OPS', active: false, createdAt: '' },
];
const posted: { path: string; body: string }[] = [];
vi.mock('../lib/api', () => ({
  friendlyError: (_e: unknown, f = '') => f,
  apiUpload: async () => ({}),
  api: async (path: string, o: { body?: string } = {}) => {
    if (o.body) posted.push({ path, body: o.body });
    if (path === '/admin/attractions') return [attraction('a1', 'Birds of Prey', 'BIRDS', true, 'p1'), attraction('a2', 'Knights', 'HORSE', true, null), attraction('a3', 'Maze', 'MAZE', false, null)];
    if (path === '/admin/staff') return staff;
    return [];
  },
}));
vi.mock('../lib/confirm', () => ({ confirmDelete: async () => true, promptText: async () => null }));
vi.mock('../lib/perms', () => ({ ROLES: ['ADMIN', 'OPS', 'FNB', 'CONTENT'], usePerms: () => ({ can: () => true }) }));

import AttractionsPage from '../app/(dashboard)/attractions/page';
import StaffPage from '../app/(dashboard)/system/staff/page';

const tbodyNames = () => [...document.querySelectorAll('.dtable tbody tr')].map((tr) => tr.querySelector('b')?.textContent).filter(Boolean);

describe('Attractions list search and filters', () => {
  beforeEach(() => sessionStorage.clear());

  it('narrows the list as you type and shows the count', async () => {
    render(<AttractionsPage />);
    await waitFor(() => expect(tbodyNames()).toHaveLength(3));
    expect(screen.getByText('3 attractions')).toBeTruthy();
    fireEvent.change(screen.getByLabelText('Search attractions'), { target: { value: 'knight' } });
    expect(tbodyNames()).toEqual(['Knights']);
    expect(screen.getByText('1 of 3 attractions')).toBeTruthy();
  });

  it('filters by status and by map pin', async () => {
    render(<AttractionsPage />);
    await waitFor(() => expect(tbodyNames()).toHaveLength(3));
    fireEvent.change(screen.getByLabelText('Any status'), { target: { value: 'off' } });
    expect(tbodyNames()).toEqual(['Maze']);
    fireEvent.change(screen.getByLabelText('Any status'), { target: { value: '' } });
    fireEvent.change(screen.getByLabelText('On map or not'), { target: { value: 'yes' } });
    expect(tbodyNames()).toEqual(['Birds of Prey']);
  });

  it('says when nothing matches and clears in one click', async () => {
    render(<AttractionsPage />);
    await waitFor(() => expect(tbodyNames()).toHaveLength(3));
    fireEvent.change(screen.getByLabelText('Search attractions'), { target: { value: 'zzz' } });
    expect(screen.getByText(/Nothing matches your search/)).toBeTruthy();
    fireEvent.click(screen.getByText('Clear search and filters'));
    expect(tbodyNames()).toHaveLength(3);
  });
});

describe('Staff list: bulk delete only reaches the rows on screen', () => {
  beforeEach(() => { sessionStorage.clear(); posted.length = 0; });

  it('select-all ticks only the filtered people', async () => {
    render(<StaffPage />);
    await waitFor(() => expect(tbodyNames()).toHaveLength(3));
    fireEvent.change(screen.getByLabelText('All roles'), { target: { value: 'OPS' } });
    expect(tbodyNames()).toEqual(['Ann Ops', 'Cat Ops']);
    fireEvent.click(screen.getByLabelText('Select all'));
    fireEvent.click(screen.getByText('Delete selected (2)'));
    await waitFor(() => expect(posted.find((p) => p.path === '/admin/staff/bulk-delete')).toBeTruthy());
    expect(JSON.parse(posted.find((p) => p.path === '/admin/staff/bulk-delete')!.body).ids.sort()).toEqual(['s1', 's3']);
  });

  it('a ticked person who is then filtered out is no longer selected', async () => {
    render(<StaffPage />);
    await waitFor(() => expect(tbodyNames()).toHaveLength(3));
    fireEvent.click(screen.getByLabelText('Select Bob Food'));
    expect(screen.getByText('Delete selected (1)')).toBeTruthy();
    fireEvent.change(screen.getByLabelText('All roles'), { target: { value: 'OPS' } });
    await waitFor(() => expect(screen.queryByText(/Delete selected/)).toBeNull());
    const table = document.querySelector('.dtable') as HTMLElement;
    expect(within(table).queryByText('Bob Food')).toBeNull();
  });
});
