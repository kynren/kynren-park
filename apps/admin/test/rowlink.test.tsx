import { describe, expect, it, vi } from 'vitest';
import { fireEvent, render, screen, waitFor } from '@testing-library/react';
import { rowLink } from '../lib/rowlink';

function Table({ open, onRemove }: { open: () => void; onRemove?: () => void }) {
  return (
    <table className="dtable">
      <tbody>
        <tr {...rowLink(open, 'rowdim')} data-testid="row">
          <td>Birds of Prey</td>
          <td><input type="checkbox" aria-label="pick" /></td>
          <td><a href="#x">link</a></td>
          <td><button onClick={onRemove}>Remove</button></td>
        </tr>
      </tbody>
    </table>
  );
}

describe('rowLink (clickable table rows)', () => {
  it('opens the record when any plain part of the row is clicked', () => {
    const open = vi.fn();
    render(<Table open={open} />);
    fireEvent.click(screen.getByText('Birds of Prey'));
    expect(open).toHaveBeenCalledTimes(1);
  });

  it('leaves buttons, links and fields in the row to do their own job', () => {
    const open = vi.fn(), remove = vi.fn();
    render(<Table open={open} onRemove={remove} />);
    fireEvent.click(screen.getByText('Remove'));
    fireEvent.click(screen.getByLabelText('pick'));
    fireEvent.click(screen.getByText('link'));
    expect(remove).toHaveBeenCalledTimes(1);
    expect(open).not.toHaveBeenCalled();
  });

  it('opens with Enter or Space from the keyboard, but not while typing inside the row', () => {
    const open = vi.fn();
    render(<Table open={open} />);
    const row = screen.getByTestId('row');
    expect(row.tabIndex).toBe(0);
    fireEvent.keyDown(row, { key: 'Enter' });
    fireEvent.keyDown(row, { key: ' ' });
    fireEvent.keyDown(screen.getByLabelText('pick'), { key: 'Enter' });
    expect(open).toHaveBeenCalledTimes(2);
  });

  it('does not open when the click was a drag to select text', () => {
    const open = vi.fn();
    render(<Table open={open} />);
    const sel = vi.spyOn(window, 'getSelection').mockReturnValue({ toString: () => 'Birds' } as Selection);
    fireEvent.click(screen.getByText('Birds of Prey'));
    expect(open).not.toHaveBeenCalled();
    sel.mockRestore();
  });

  it('keeps the row’s own classes', () => {
    render(<Table open={() => undefined} />);
    expect(screen.getByTestId('row').className).toBe('rowlink rowdim');
  });
});

// A real page: clicking an attraction's row opens its edit panel, its Remove button does not.
vi.mock('next/navigation', () => ({ useRouter: () => ({ push: vi.fn() }), usePathname: () => '/attractions' }));
vi.mock('../lib/api', () => ({
  friendlyError: (_e: unknown, f = '') => f,
  apiUpload: async () => ({}),
  api: async (path: string) => (path === '/admin/attractions'
    ? [{ id: 'a1', name: 'Birds of Prey', slug: 'b', category: 'BIRDS', tagline: null, synopsis: '', durationMins: 30, heroImage: null, images: [], wheelchairAccessible: true, hasAudioDescription: false, hasCaptioning: false, hasBSL: false, sensoryNotes: null, sortOrder: 0, active: true, poiId: null }]
    : []),
}));
const confirmDelete = vi.fn().mockResolvedValue(false);
vi.mock('../lib/confirm', () => ({ confirmDelete: (...a: unknown[]) => confirmDelete(...a) }));

import AttractionsPage from '../app/(dashboard)/attractions/page';

describe('Attractions table', () => {
  it('opens the edit panel when a row is clicked', async () => {
    render(<AttractionsPage />);
    await waitFor(() => screen.getByText('Birds of Prey'));
    fireEvent.click(screen.getByText('Birds of Prey'));
    await waitFor(() => expect(screen.getByText('Edit attraction')).toBeTruthy());
    expect(screen.getByRole('dialog')).toBeTruthy();
  });

  it('asks before removing and does not open the panel when Remove is pressed', async () => {
    render(<AttractionsPage />);
    await waitFor(() => screen.getByText('Birds of Prey'));
    fireEvent.click(screen.getByText('Remove'));
    await waitFor(() => expect(confirmDelete).toHaveBeenCalled());
    expect(screen.queryByText('Edit attraction')).toBeNull();
  });
});
