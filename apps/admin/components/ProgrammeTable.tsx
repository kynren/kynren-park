import { rowLink } from '../lib/rowlink';
import { clashesWith, statusText, type ShowTime } from '../lib/programme';
import type { Shows } from '../lib/useShows';

/** A day's shows in start order, each with Edit and Delete. */
export function ProgrammeTable<T extends ShowTime>({ rows, empty, repeated, shows, onEdit, onRemove }: {
  rows: T[]; empty: string; repeated?: Set<string>; shows: Shows; onEdit: (row: T) => void; onRemove: (row: T) => void;
}) {
  return (
    <div className="progwrap">
    <table className="dtable progtable">
      <thead><tr><th>Show</th><th>Start</th><th>End</th><th>Status</th><th>Overlapping</th><th></th></tr></thead>
      <tbody>
        {rows.length === 0 && <tr><td colSpan={6} style={{ color: 'var(--muted)' }}>{empty}</td></tr>}
        {rows.map((w) => (
          <tr key={w.id} {...rowLink(() => onEdit(w))}>
            <td>
              <b>{w.attraction.name}</b>{repeated?.has(w.id) && <span className="tag-off" style={{ marginLeft: 8 }}>Listed twice</span>}
              {clashesWith(rows, { attractionId: w.attraction.id, start: w.start, end: w.end }, shows.overlaps).length > 0 && <span className="tag-clash">Runs into another show</span>}
            </td>
            <td>{w.start}</td>
            <td>{w.end}</td>
            <td><span className={`pill-status ${w.status}`}>{statusText(w.status)}</span></td>
            <td>
              <label className="checkline">
                <input type="checkbox" aria-label={`${w.attraction.name} can overlap with any show`} checked={shows.overlaps(w.attraction.id)} onChange={(e) => shows.setOverlap(w.attraction.id, e.target.checked)} />
              </label>
            </td>
            <td style={{ whiteSpace: 'nowrap', textAlign: 'right' }}>
              <button className="tbtn" onClick={() => onEdit(w)}>Edit</button>{' '}
              <button className="tbtn danger" onClick={() => onRemove(w)}>Delete</button>
            </td>
          </tr>
        ))}
      </tbody>
    </table>
    </div>
  );
}
