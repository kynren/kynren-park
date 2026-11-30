'use client';

import { useEffect, useMemo, useState } from 'react';

export interface FilterOption { value: string; label: string }

export interface FilterDef<T> {
  key: string;
  /** Shown as the dropdown's first choice, e.g. "All categories". */
  label: string;
  options: FilterOption[];
  /** The row's value(s) for this filter; a row matches when any of them equals the chosen option. */
  get: (row: T) => string | string[] | null | undefined;
}

export interface TableFilterOptions<T> {
  /** The text a row can be found by (name, email, title…). */
  search?: (row: T) => (string | null | undefined)[];
  filters?: FilterDef<T>[];
}

/** Lower-case, without accents, so "cafe" finds "Café". */
export const fold = (s: string) => s.normalize('NFD').replace(/\p{Diacritic}/gu, '').toLowerCase();

/** Every word typed must appear somewhere in the row's searchable text. */
export function matchesSearch(haystack: (string | null | undefined)[], query: string): boolean {
  const words = fold(query).split(/\s+/).filter(Boolean);
  if (words.length === 0) return true;
  const text = fold(haystack.filter(Boolean).join(' \u0001 '));
  return words.every((w) => text.includes(w));
}

export function filterRows<T>(rows: T[], opts: TableFilterOptions<T>, query: string, values: Record<string, string>): T[] {
  return rows.filter((row) => {
    if (opts.search && !matchesSearch(opts.search(row), query)) return false;
    for (const f of opts.filters ?? []) {
      const want = values[f.key];
      if (!want) continue;
      const got = f.get(row);
      const list = Array.isArray(got) ? got : [got];
      if (!list.some((g) => (g ?? '') === want)) return false;
    }
    return true;
  });
}

/** Dropdown choices built from the values actually present in the rows, sorted by label. */
export function optionsFrom<T>(rows: T[], get: (row: T) => string | null | undefined, label: (v: string) => string = (v) => v): FilterOption[] {
  const seen = new Set<string>();
  for (const r of rows) { const v = get(r); if (v) seen.add(v); }
  return [...seen].map((v) => ({ value: v, label: label(v) })).sort((a, b) => a.label.localeCompare(b.label));
}

const KEY = (id: string) => `kynren_admin_table_${id}`;

/**
 * Search box + dropdown filters for a table. The choice is kept for the browser tab, so opening a record and coming
 * back leaves the list as it was. `id` must be unique per table.
 */
export function useTableFilter<T>(id: string, rows: T[], opts: TableFilterOptions<T>) {
  const [query, setQuery] = useState('');
  const [values, setValues] = useState<Record<string, string>>({});
  const [loaded, setLoaded] = useState(false);

  useEffect(() => {
    try {
      const raw = sessionStorage.getItem(KEY(id));
      if (raw) { const s = JSON.parse(raw); setQuery(s.q ?? ''); setValues(s.v ?? {}); }
    } catch { /* nothing saved, or storage blocked */ }
    setLoaded(true);
  }, [id]);
  useEffect(() => {
    if (!loaded) return;
    try { sessionStorage.setItem(KEY(id), JSON.stringify({ q: query, v: values })); } catch { /* storage blocked */ }
  }, [id, query, values, loaded]);

  const filtered = useMemo(() => filterRows(rows, opts, query, values), [rows, query, values]); // eslint-disable-line react-hooks/exhaustive-deps
  const active = query.trim() !== '' || Object.values(values).some(Boolean);

  return {
    rows: filtered,
    total: rows.length,
    query,
    setQuery,
    values,
    setValue: (key: string, value: string) => setValues((v) => ({ ...v, [key]: value })),
    clear: () => { setQuery(''); setValues({}); },
    active,
    filters: opts.filters ?? [],
    hasSearch: !!opts.search,
    /** Changes whenever the search or a filter changes: pass to usePaged to go back to page 1. */
    key: `${query}|${JSON.stringify(values)}`,
  };
}

export type TableFilterState<T> = ReturnType<typeof useTableFilter<T>>;
