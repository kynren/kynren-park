import { describe, expect, it, vi } from 'vitest';
import { fireEvent, render, screen, waitFor } from '@testing-library/react';

const calls: { path: string; method: string; body?: any }[] = [];
let fail = false;
vi.mock('../lib/api', () => ({
  friendlyError: (_: unknown, f = '') => f,
  api: async (path: string, o: { method?: string; body?: string } = {}) => {
    calls.push({ path, method: o.method ?? 'GET', body: o.body ? JSON.parse(o.body) : undefined });
    if (o.method === 'PATCH' && fail) throw new Error('no');
    if (path.startsWith('/schedule')) return [{ id: 's1', startTime: '2026-12-03T11:00:00.000Z', endTime: '2026-12-03T11:30:00.000Z', status: 'SCHEDULED', revisedStart: null, attraction: { id: 'maze', name: 'Maze', category: 'MAZE' } }];
    if (path === '/admin/attractions') return [{ id: 'maze', name: 'Maze', category: 'MAZE', canOverlap: false }];
    return {};
  },
}));

import ShowsAdmin from '../app/(dashboard)/shows/page';

describe('overlapping shows', () => {
  it('marks a show as overlapping from the Shows page, and puts the box back if saving fails', async () => {
    render(<ShowsAdmin />);
    const box = (await screen.findByLabelText('Maze can overlap with any show')) as HTMLInputElement;
    await waitFor(() => expect(box.checked).toBe(false));
    fireEvent.click(box);
    await waitFor(() => expect(calls.find((c) => c.method === 'PATCH')).toEqual({ path: '/admin/attractions/maze', method: 'PATCH', body: { canOverlap: true } }));
    expect(box.checked).toBe(true);
    fail = true;
    fireEvent.click(box);
    await screen.findByText('Could not save the overlapping setting.');
    expect(box.checked).toBe(true);
  });
});
