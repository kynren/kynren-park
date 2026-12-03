import { describe, expect, it, vi, beforeEach } from 'vitest';
import { fireEvent, render, screen, waitFor, cleanup } from '@testing-library/react';
import { afterEach } from 'vitest';
import { daysWith, listDays, longDate, repeatedIds } from '../lib/programme';

const calls: { path: string; method: string; body?: any }[] = [];
const today = new Date().getDay();
const a = { id: 'birds', name: 'Birds' };
let weekly: any[] = [];
let special: any = { special: false, slots: [], label: null };
vi.mock('../lib/api', () => ({
  friendlyError: (_: unknown, f = '') => f,
  api: async (path: string, o: { method?: string; body?: string } = {}) => {
    const method = o.method ?? 'GET';
    calls.push({ path, method, body: o.body ? JSON.parse(o.body) : undefined });
    if (path === '/admin/attractions') return [a];
    if (path === '/admin/weekly-sessions' && method === 'GET') return weekly;
    if (path === '/admin/weekly-sessions') return { created: 6, updated: 1 };
    if (path === '/admin/special-days' && method === 'GET') return [];
    if (path.startsWith('/admin/special-days/') && method === 'GET') return { date: path.split('/').pop(), ...special };
    return {};
  },
}));

import ScheduleAdmin from '../app/(dashboard)/app-settings/schedule/page';

beforeEach(() => {
  calls.length = 0;
  weekly = [
    { id: '1', dayOfWeek: today, start: '10:00', end: '11:00', status: 'SCHEDULED', attraction: a },
    { id: '2', dayOfWeek: today, start: '10:00', end: '12:00', status: 'SCHEDULED', attraction: a },
  ];
  special = { special: false, slots: [], label: null };
});
afterEach(cleanup);

describe('programme helpers', () => {
  it('finds repeats, the days with a show, and says days and dates plainly', () => {
    expect([...repeatedIds(weekly)]).toEqual(['2']);
    expect(daysWith(weekly, 'birds', '10:00')).toEqual([today]);
    expect(listDays([0, 1, 3])).toBe('Monday, Wednesday and Sunday');
    expect(longDate('2026-12-25')).toBe('Friday 25 December 2026');
  });
});

describe('Program Schedule', () => {
  it('warns about shows listed twice and adds a show to every ticked day', async () => {
    render(<ScheduleAdmin />);
    expect(await screen.findByText(/1 show time is listed twice/)).toBeTruthy();
    expect(screen.getByText('Listed twice')).toBeTruthy();
    fireEvent.click(screen.getByText('+ Add session'));
    fireEvent.click(screen.getByText('All days'));
    fireEvent.click(screen.getByText('Create'));
    await waitFor(() => expect(calls.find((c) => c.method === 'POST')?.body.days.sort()).toEqual([0, 1, 2, 3, 4, 5, 6]));
    expect(await screen.findByText('Saved: added on 6 days, updated on 1.')).toBeTruthy();
  });

  it('gives a single date its own programme', async () => {
    render(<ScheduleAdmin />);
    fireEvent.click(screen.getByRole('tab', { name: 'Special dates' }));
    fireEvent.change(screen.getByLabelText('Date'), { target: { value: '2026-12-25' } });
    expect(await screen.findByText('Friday 25 December 2026 follows the usual Friday programme')).toBeTruthy();
    fireEvent.change(screen.getByLabelText('Name (optional)'), { target: { value: 'Christmas' } });
    fireEvent.click(screen.getByText('Start with no shows'));
    await waitFor(() => expect(calls.find((c) => c.method === 'POST')).toEqual({ path: '/admin/special-days', method: 'POST', body: { date: '2026-12-25', from: 'empty', label: 'Christmas' } }));
  });
});
