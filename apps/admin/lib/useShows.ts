import { useCallback, useEffect, useState } from 'react';
import { api, friendlyError } from './api';
import type { Show } from './programme';

/** The shows, with a way to mark one as overlapping (a setting of the show, so it applies to all its times). */
export function useShows() {
  const [shows, setShows] = useState<Show[]>([]);
  const [error, setError] = useState('');
  useEffect(() => { api<Show[]>('/admin/attractions').then(setShows).catch(() => setError('Could not load the shows.')); }, []);

  const overlaps = useCallback((id: string) => shows.find((s) => s.id === id)?.canOverlap === true, [shows]);

  /** Saves the setting; the box goes back and false is returned if that fails. */
  const setOverlap = useCallback(async (id: string, canOverlap: boolean) => {
    const mark = (on: boolean) => setShows((list) => list.map((s) => (s.id === id ? { ...s, canOverlap: on } : s)));
    mark(canOverlap);
    setError('');
    try {
      await api(`/admin/attractions/${id}`, { method: 'PATCH', body: JSON.stringify({ canOverlap }) });
      return true;
    } catch (e) {
      mark(!canOverlap);
      setError(friendlyError(e, 'Could not save the overlapping setting.'));
      return false;
    }
  }, []);

  return { shows, overlaps, setOverlap, error };
}

export type Shows = ReturnType<typeof useShows>;
