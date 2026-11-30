'use client';

import type { TableFilterState } from '../lib/tableFilter';

/** The search box, filter dropdowns and result count above a table. */
export function TableToolbar<T>({ f, placeholder = 'Search…', noun = 'items' }: {
  f: TableFilterState<T>;
  placeholder?: string;
  /** What the rows are, for the count: "3 of 12 attractions". */
  noun?: string;
}) {
  return (
    <div className="tabletools" role="search">
      {f.hasSearch && (
        <div className="tablesearch">
          <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" aria-hidden><circle cx="11" cy="11" r="7" /><path d="M21 21l-4-4" /></svg>
          <input
            type="search"
            value={f.query}
            onChange={(e) => f.setQuery(e.target.value)}
            onKeyDown={(e) => { if (e.key === 'Escape' && f.query) { e.stopPropagation(); f.setQuery(''); } }}
            placeholder={placeholder}
            aria-label={placeholder.replace(/…$/, '')}
          />
        </div>
      )}
      {f.filters.map((d) => (
        <select
          key={d.key}
          className={`tablefilter ${f.values[d.key] ? 'on' : ''}`}
          value={f.values[d.key] ?? ''}
          onChange={(e) => f.setValue(d.key, e.target.value)}
          aria-label={d.label}
        >
          <option value="">{d.label}</option>
          {d.options.map((o) => <option key={o.value} value={o.value}>{o.label}</option>)}
        </select>
      ))}
      {f.active && <button type="button" className="tbtn" onClick={f.clear}>Clear</button>}
      <span className="tablecount" aria-live="polite">
        {f.active ? `${f.rows.length} of ${f.total} ${noun}` : `${f.total} ${noun}`}
      </span>
    </div>
  );
}

/** The table row shown when the search or filters leave nothing. */
export function NoMatches({ colSpan, onClear }: { colSpan: number; onClear: () => void }) {
  return (
    <tr>
      <td colSpan={colSpan}>
        Nothing matches your search. <button type="button" className="linkbtn" onClick={onClear}>Clear search and filters</button>
      </td>
    </tr>
  );
}
