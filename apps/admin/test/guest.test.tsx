import { describe, expect, it, vi, beforeEach } from 'vitest';
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react';

vi.mock('next/navigation', () => ({ useRouter: () => ({ push: vi.fn() }), usePathname: () => '/app-settings/guest-experience' }));
vi.mock('socket.io-client', () => ({ io: () => ({ on: vi.fn(), emit: vi.fn(), disconnect: vi.fn() }) }));

let settings: any, stamps: any[], ratings: any, schedule: any[];
const calls: { path: string; method: string; body?: any }[] = [];
vi.mock('../lib/api', () => ({
  API_URL: 'http://api.test',
  friendlyError: (e: unknown, f = '') => (e instanceof Error ? e.message : f),
  api: async (path: string, o: { method?: string; body?: string } = {}) => {
    const method = o.method ?? 'GET';
    const body = o.body ? JSON.parse(o.body) : undefined;
    calls.push({ path, method, body });
    if (path === '/admin/guest/settings') { if (method === 'PUT') settings = { ...settings, ...body }; return settings; }
    if (path === '/admin/guest/stamps' && method === 'GET') return stamps;
    if (path === '/admin/guest/stamps' && method === 'POST') { const s = { id: 'n', code: 'NEWCODE234', link: 'kynren://stamp/NEWCODE234', sortOrder: 0, poiId: null, ...body }; stamps = [...stamps, s]; return s; }
    if (path === '/admin/pois') return [{ id: 'p1', name: 'Viking village', type: 'ATTRACTION' }];
    if (path === '/wallet/status') return { apple: false, google: false };
    if (path.startsWith('/admin/guest/ratings/comments')) return [{ id: 'c1', kind: 'attraction', targetId: 'a1', date: '2026-11-29', stars: 2, comment: 'Too cold to sit for long', recommend: null }];
    if (path.startsWith('/admin/guest/ratings')) return ratings;
    if (path.startsWith('/schedule?')) return schedule;
    return {};
  },
}));
vi.mock('../lib/confirm', () => ({ confirmDelete: vi.fn().mockResolvedValue(true), confirmAction: vi.fn().mockResolvedValue(true), promptText: vi.fn() }));
vi.mock('../lib/toast', () => ({ toastSuccess: vi.fn(), toastError: vi.fn() }));

import GuestPage from '../app/(dashboard)/app-settings/guest-experience/page';
import RatingsPage from '../app/(dashboard)/ratings/page';
import SchedulePage from '../app/(dashboard)/schedule/page';
import { starsText } from '../lib/ratings';
import { sameShow } from '../lib/schedule';

beforeEach(() => {
  sessionStorage.clear();
  calls.length = 0;
  settings = { helpPhone: '', helpText: '', passportEnabled: false, passportTitle: 'Storied Lands passport', passportReward: '' };
  stamps = [{ id: 's1', code: 'ABCDEFGH23', link: 'kynren://stamp/ABCDEFGH23', name: 'The longship', clue: 'By the river', emoji: '🛡️', poiId: 'p1', sortOrder: 0, active: true }];
  ratings = {
    from: '2026-11-01',
    summary: [
      { kind: 'attraction', targetId: 'a1', name: 'Vikings', count: 3, average: 3.7, stars: [0, 1, 0, 1, 1], comments: 1 },
      { kind: 'visit', targetId: '', name: 'The whole visit', count: 4, average: 4.5, stars: [0, 0, 0, 2, 2], comments: 0 },
    ],
    recommend: { yes: 3, answered: 4 },
  };
  schedule = [{ id: 'w1:2026-11-30', attractionId: 'a1', startTime: '2026-11-30T20:00:00.000Z', endTime: '2026-11-30T21:00:00.000Z', status: 'SCHEDULED', revisedStart: null, note: null, crowd: null, attraction: { id: 'a1', name: 'Vikings', category: 'VIKINGS' } }];
});

describe('Guest experience page', () => {
  it('saves the help number', async () => {
    render(<GuestPage />);
    await waitFor(() => expect(screen.getByText('The longship')).toBeTruthy());
    fireEvent.change(screen.getByPlaceholderText('e.g. 01388 123456'), { target: { value: '01388 555000' } });
    fireEvent.click(screen.getAllByRole('button', { name: 'Save' })[0]);
    await waitFor(() => expect(calls.some((c) => c.method === 'PUT' && c.body?.helpPhone === '01388 555000')).toBe(true));
  });

  it('turns the passport on and adds a stamp, with where it is', async () => {
    render(<GuestPage />);
    await waitFor(() => expect(screen.getByText('The longship')).toBeTruthy());
    expect(within(screen.getByText('The longship').closest('tr')!).getByText('Viking village')).toBeTruthy();
    fireEvent.click(screen.getByLabelText('Shown in the app'));
    await waitFor(() => expect(calls.some((c) => c.method === 'PUT' && c.body?.passportEnabled === true)).toBe(true));
    fireEvent.click(screen.getByText('+ Add stamp'));
    fireEvent.change(screen.getByPlaceholderText('e.g. The Viking longship'), { target: { value: 'The dragon' } });
    fireEvent.click(screen.getByLabelText('Use 🐉'));
    fireEvent.click(screen.getByRole('button', { name: 'Add stamp' }));
    await waitFor(() => expect(calls.find((c) => c.method === 'POST' && c.path === '/admin/guest/stamps')?.body).toMatchObject({ name: 'The dragon', emoji: '🐉', active: true }));
  });

  it('shows a printable poster whose QR holds the stamp link', async () => {
    render(<GuestPage />);
    await waitFor(() => expect(screen.getByText('The longship')).toBeTruthy());
    fireEvent.click(screen.getByRole('button', { name: 'Poster' }));
    expect(screen.getByText('Poster for “The longship”')).toBeTruthy();
    expect(document.querySelector('.stampposter svg')).toBeTruthy();
  });

  it('says plainly that wallets are not set up', async () => {
    render(<GuestPage />);
    await waitFor(() => expect(screen.getByText(/Not set up yet, so the app does not offer it/)).toBeTruthy());
  });
});

describe('Guest ratings page', () => {
  it('shows averages, star spread and the recommend share, and opens the comments', async () => {
    render(<RatingsPage />);
    await waitFor(() => expect(screen.getByText('Vikings')).toBeTruthy());
    expect(screen.getByText('75%')).toBeTruthy();
    expect(screen.getByText('4.5 ★')).toBeTruthy();
    fireEvent.click(screen.getByText('Vikings'));
    await waitFor(() => expect(screen.getByText('Too cold to sit for long')).toBeTruthy());
  });
  it('turns averages into stars', () => {
    expect(starsText(3.7)).toBe('★★★½');
    expect(starsText(3.8)).toBe('★★★★');
    expect(starsText(1)).toBe('★');
  });
});

describe('Live Schedule: how full', () => {
  it('sets and clears "Filling up" without a notification', async () => {
    render(<SchedulePage />);
    await waitFor(() => expect(screen.getByText('Vikings')).toBeTruthy());
    fireEvent.click(screen.getByRole('button', { name: 'Filling up' }));
    await waitFor(() => expect(calls.find((c) => c.path.endsWith('/crowd'))?.body).toEqual({ crowd: 'filling' }));
    expect(screen.getByRole('button', { name: 'Filling up' }).getAttribute('aria-pressed')).toBe('true');
    fireEvent.click(screen.getByRole('button', { name: 'Filling up' }));
    await waitFor(() => expect(calls.filter((c) => c.path.endsWith('/crowd')).pop()?.body).toEqual({ crowd: null }));
  });
  it('matches a live change to a show still held under its weekly-slot id', () => {
    const s = { id: 'w1:2026-11-30', startTime: '2026-11-30T20:00:00.000Z', attractionId: 'a1', attraction: { id: 'a1' } };
    expect(sameShow(s, { id: 'real1', attractionId: 'a1', startTime: '2026-11-30T20:00:00.000Z' })).toBe(true);
    expect(sameShow(s, { id: 'real1', attractionId: 'a1', startTime: '2026-11-30T21:00:00.000Z' })).toBe(false);
    expect(sameShow(s, { id: 'w1:2026-11-30', attractionId: 'zz' })).toBe(true);
  });
});
