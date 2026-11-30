import { describe, expect, it, vi, beforeEach } from 'vitest';
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react';

vi.mock('next/navigation', () => ({ useRouter: () => ({ push: vi.fn() }), usePathname: () => '/app-settings/facility-categories' }));

type Cat = { key: string; label: string; emoji: string; color: string; sortOrder: number; visible: boolean; builtIn: boolean; inUse: number };
let cats: Cat[];
const calls: { path: string; method: string; body?: any }[] = [];
vi.mock('../lib/api', () => ({
  friendlyError: (e: unknown, f = '') => (e instanceof Error ? e.message : f),
  api: async (path: string, o: { method?: string; body?: string } = {}) => {
    const method = o.method ?? 'GET';
    calls.push({ path, method, body: o.body ? JSON.parse(o.body) : undefined });
    if (path === '/admin/facility-categories' && method === 'GET') return cats;
    if (path === '/admin/facility-categories' && method === 'POST') {
      const b = JSON.parse(o.body!);
      cats = [...cats, { key: b.label.toUpperCase().replace(/\W+/g, '_'), ...b, sortOrder: cats.length, builtIn: false, inUse: 0 }];
      return cats[cats.length - 1];
    }
    if (method === 'DELETE') { const key = path.split('/')[3].split('?')[0]; cats = cats.filter((c) => c.key !== key); return { deleted: true }; }
    return {};
  },
}));
const confirmDelete = vi.fn().mockResolvedValue(true);
vi.mock('../lib/confirm', () => ({ confirmDelete: (...a: unknown[]) => confirmDelete(...a) }));

import Page from '../app/(dashboard)/app-settings/facility-categories/page';

const rowNames = () => [...document.querySelectorAll('.dtable tbody tr b')].map((b) => b.textContent);

beforeEach(() => {
  sessionStorage.clear();
  calls.length = 0;
  cats = [
    { key: 'RESTROOM', label: 'Toilets', emoji: '🚻', color: '#3a86c8', sortOrder: 0, visible: true, builtIn: true, inUse: 4 },
    { key: 'LOCKERS', label: 'Lockers', emoji: '🔒', color: '#6b6460', sortOrder: 1, visible: false, builtIn: false, inUse: 2 },
    { key: 'INFO', label: 'Information', emoji: 'ℹ️', color: '#6d5df6', sortOrder: 2, visible: true, builtIn: true, inUse: 0 },
  ];
});

describe('Facility categories page', () => {
  it('lists the categories with how many facilities use each and whether they are shown', async () => {
    render(<Page />);
    await waitFor(() => expect(rowNames()).toEqual(['Toilets', 'Lockers', 'Information']));
    const lockers = screen.getByText('Lockers').closest('tr')!;
    expect(within(lockers).getByText('2')).toBeTruthy();
    expect(within(lockers).getByText('Hidden')).toBeTruthy();
    expect(within(screen.getByText('Toilets').closest('tr')!).getByText('Built in')).toBeTruthy();
  });

  it('adds a new category with a name, symbol and colour', async () => {
    render(<Page />);
    await waitFor(() => expect(rowNames()).toHaveLength(3));
    fireEvent.click(screen.getByText('+ Add category'));
    fireEvent.change(screen.getByPlaceholderText('e.g. Water refill'), { target: { value: 'Water refill' } });
    fireEvent.click(screen.getByLabelText('Use 🚰'));
    fireEvent.click(screen.getByLabelText('Colour #22b365'));
    fireEvent.click(screen.getByRole('button', { name: 'Add category' }));
    await waitFor(() => expect(calls.some((c) => c.method === 'POST' && c.path === '/admin/facility-categories')).toBe(true));
    expect(calls.find((c) => c.method === 'POST')!.body).toEqual({ label: 'Water refill', emoji: '🚰', color: '#22b365', visible: true });
    await waitFor(() => expect(rowNames()).toContain('Water refill'));
  });

  it('a built-in category can be edited but offers no delete', async () => {
    render(<Page />);
    await waitFor(() => expect(rowNames()).toHaveLength(3));
    fireEvent.click(screen.getByText('Toilets'));
    await waitFor(() => expect(screen.getByText('Edit category')).toBeTruthy());
    expect(screen.queryByText('Delete category')).toBeNull();
    expect(screen.getByText(/cannot delete|not delete it/i)).toBeTruthy();
  });

  it('deleting a category in use asks where its facilities go, then moves them', async () => {
    render(<Page />);
    await waitFor(() => expect(rowNames()).toHaveLength(3));
    fireEvent.click(screen.getByText('Lockers'));
    await waitFor(() => expect(screen.getByText('Delete category')).toBeTruthy());
    fireEvent.click(screen.getByText('Delete category'));
    await waitFor(() => expect(screen.getByText(/Choose where the 2 facilities/)).toBeTruthy());
    expect(calls.some((c) => c.method === 'DELETE')).toBe(false);
    fireEvent.change(screen.getByDisplayValue('Choose a category…'), { target: { value: 'INFO' } });
    fireEvent.click(screen.getByText('Delete category'));
    await waitFor(() => expect(calls.some((c) => c.method === 'DELETE')).toBe(true));
    expect(calls.find((c) => c.method === 'DELETE')!.path).toBe('/admin/facility-categories/LOCKERS?moveTo=INFO');
    await waitFor(() => expect(rowNames()).toEqual(['Toilets', 'Information']));
  });

  it('moves a category down the list', async () => {
    render(<Page />);
    await waitFor(() => expect(rowNames()).toHaveLength(3));
    fireEvent.click(screen.getByLabelText('Move Toilets down'));
    await waitFor(() => expect(calls.some((c) => c.path === '/admin/facility-categories/order')).toBe(true));
    expect(calls.find((c) => c.path === '/admin/facility-categories/order')!.body).toEqual({ keys: ['LOCKERS', 'RESTROOM', 'INFO'] });
  });
});
