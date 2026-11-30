import { describe, expect, it, vi, beforeEach } from 'vitest';
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react';

vi.mock('next/navigation', () => ({ useRouter: () => ({ push: vi.fn() }), usePathname: () => '/system/backups' }));

let role = 'ADMIN';
vi.mock('../lib/perms', () => ({ usePerms: () => ({ role, perms: {}, can: () => true }) }));

const hour = 3_600_000;
const iso = (msAgo: number) => new Date(Date.now() - msAgo).toISOString();
let snapshots: any[];
let db: any;
const calls: { path: string; method: string; body?: any }[] = [];
vi.mock('../lib/api', () => ({
  API_URL: 'http://api.test',
  getToken: () => 't',
  friendlyError: (e: unknown, f = '') => (e instanceof Error ? e.message : f),
  api: async (path: string, o: { method?: string; body?: string } = {}) => {
    const method = o.method ?? 'GET';
    calls.push({ path, method, body: o.body ? JSON.parse(o.body) : undefined });
    if (path === '/admin/backups/snapshots' && method === 'GET') return snapshots;
    if (path === '/admin/backups/database') return db;
    if (path === '/admin/backups/snapshots' && method === 'POST') {
      const s = { id: 'new', kind: 'manual', label: JSON.parse(o.body!).label || null, createdBy: 'Sam', size: 15000, counts: { Attraction: 6 }, schema: 'm', createdAt: iso(0) };
      snapshots = [s, ...snapshots];
      return { skipped: false, ...s };
    }
    if (path === '/admin/backups/snapshots/s1' && method === 'GET') {
      return { ...snapshots.find((s) => s.id === 's1'), missingPictures: 0, sameSchema: true,
        tables: [{ table: 'Attraction', label: 'Attractions and shows', rows: 6 }],
        changes: [{ table: 'Attraction', label: 'Attractions and shows', back: ['Birds'], removed: ['Dragons'], changed: ['Vikings'] }] };
    }
    if (path.endsWith('/restore')) {
      return { restoredFrom: 's1', safetySnapshotId: 'safe', restored: { Attraction: 6 }, hidden: [{ table: 'Attraction', label: 'Attractions and shows', name: 'Dragons' }], warnings: [] };
    }
    if (method === 'DELETE') { snapshots = snapshots.filter((s) => !path.endsWith(s.id)); return { ok: true }; }
    return {};
  },
}));
const confirmDelete = vi.fn().mockResolvedValue(true);
vi.mock('../lib/confirm', () => ({ confirmDelete: (...a: unknown[]) => confirmDelete(...a), confirmAction: vi.fn().mockResolvedValue(true) }));
vi.mock('../lib/toast', () => ({ toastSuccess: vi.fn(), toastError: vi.fn() }));

import Page from '../app/(dashboard)/system/backups/page';
import { describeSnapshot, formatBytes } from '../lib/backups';

beforeEach(() => {
  sessionStorage.clear();
  calls.length = 0;
  confirmDelete.mockClear();
  role = 'ADMIN';
  snapshots = [
    { id: 's2', kind: 'auto', label: null, createdBy: 'Alex', size: 15600, counts: { Attraction: 6, PointOfInterest: 23 }, schema: 'm', createdAt: iso(1 * hour) },
    { id: 's1', kind: 'manual', label: 'Before the season', createdBy: 'Sam', size: 15500, counts: { Attraction: 6 }, schema: 'm', createdAt: iso(30 * hour) },
  ];
  db = { available: true, health: 'ok', keepDays: 14, encrypted: true, offsite: false, lastRun: null,
    latest: { name: 'kynren-park-nightly-20261130.dump.gpg', size: 45_700_000, takenAt: iso(9 * hour) },
    backups: [{ name: 'kynren-park-nightly-20261130.dump.gpg', size: 45_700_000, takenAt: iso(9 * hour) }] };
});

describe('Backups page', () => {
  it('lists real snapshots from the server, saying what each one is', async () => {
    render(<Page />);
    await waitFor(() => expect(screen.getByText('Before changes by Alex')).toBeTruthy());
    expect(screen.getByText('Before the season')).toBeTruthy();
    expect(within(screen.getByText('Before the season').closest('tr')!).getByText('Taken by staff')).toBeTruthy();
    expect(screen.getByText('Content snapshots kept').previousSibling!.textContent).toBe('2');
  });

  it('takes a named snapshot', async () => {
    render(<Page />);
    await waitFor(() => expect(screen.getByText('Before the season')).toBeTruthy());
    fireEvent.click(screen.getByText('Take snapshot now'));
    fireEvent.change(screen.getByPlaceholderText('e.g. Before the 2027 season'), { target: { value: 'New map' } });
    fireEvent.click(screen.getByRole('button', { name: 'Take snapshot' }));
    await waitFor(() => expect(screen.getByText('New map')).toBeTruthy());
    expect(calls.find((c) => c.method === 'POST')!.body).toEqual({ label: 'New map' });
  });

  it('shows what a restore would change, restores after a warning, and offers to undo it', async () => {
    render(<Page />);
    await waitFor(() => expect(screen.getByText('Before the season')).toBeTruthy());
    fireEvent.click(screen.getByText('Before the season'));
    await waitFor(() => expect(screen.getByText('Brings back 1')).toBeTruthy());
    expect(screen.getByText('Removes 1')).toBeTruthy();
    expect(screen.getByText('Changes 1')).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Restore this snapshot' }));
    await waitFor(() => expect(screen.getByText('Restored.')).toBeTruthy());
    expect(confirmDelete.mock.calls[0][0]).toMatch(/not touched/);
    expect(calls.find((c) => c.path.endsWith('/restore'))!.body).toEqual({ confirm: true });
    expect(screen.getByRole('status').textContent).toMatch(/Dragons/);
    fireEvent.click(screen.getByRole('button', { name: 'Undo this restore' }));
    await waitFor(() => expect(calls.some((c) => c.path === '/admin/backups/snapshots/safe/restore')).toBe(true));
  });

  it('staff who are not admins can look and take snapshots but not restore, upload or delete', async () => {
    role = 'CONTENT';
    render(<Page />);
    await waitFor(() => expect(screen.getByText('Before the season')).toBeTruthy());
    expect(screen.queryByText('Upload a snapshot')).toBeNull();
    fireEvent.click(screen.getByText('Before the season'));
    await waitFor(() => expect(screen.getByText('Only admins can restore.')).toBeTruthy());
    expect(screen.queryByRole('button', { name: 'Restore this snapshot' })).toBeNull();
    expect(screen.queryByRole('button', { name: 'Delete' })).toBeNull();
  });

  it('shows the nightly full database backups, and warns when they stop', async () => {
    render(<Page />);
    await waitFor(() => expect(screen.getByText('Before the season')).toBeTruthy());
    fireEvent.click(screen.getByRole('tab', { name: 'Full database backups' }));
    expect(screen.getByText('kynren-park-nightly-20261130.dump.gpg')).toBeTruthy();
    expect(screen.getByText(/Only the offline key can open these copies/)).toBeTruthy();
    cleanupAndRender({ ...db, health: 'late', latest: { ...db.latest, takenAt: iso(50 * hour) } });
    await waitFor(() => expect(screen.getByText(/more than a day old/)).toBeTruthy());
  });

  it('describes snapshots and sizes plainly', () => {
    expect(describeSnapshot({ kind: 'auto', label: null, createdBy: null })).toBe('Before staff changes');
    expect(describeSnapshot({ kind: 'nightly', label: null, createdBy: null })).toBe('Nightly automatic snapshot');
    expect(describeSnapshot({ kind: 'before-restore', label: 'Before restoring the snapshot of 1 Dec', createdBy: 'Sam' })).toBe('Before restoring the snapshot of 1 Dec');
    expect(formatBytes(15500)).toBe('15 KB');
    expect(formatBytes(45_700_000)).toBe('43.6 MB');
  });
});

function cleanupAndRender(nextDb: any) {
  db = nextDb;
  document.body.innerHTML = '';
  render(<Page />);
  fireEvent.click(screen.getByRole('tab', { name: 'Full database backups' }));
}
