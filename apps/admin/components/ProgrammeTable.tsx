import { rowLink } from '../lib/rowlink';
import { statusText, type ShowTime } from '../lib/programme';

/** A day's shows in start order, each with Edit and Delete. */
export function ProgrammeTable<T extends ShowTime>({ rows, empty, repeated, onEdit, onRemove }: {
  rows: T[]; empty: string; repeated?: Set<string>; onEdit: (row: T) => void; onRemove: (row: T) => void;
}) {
  return (
    <table className="dtable">
      <thead><tr><th>Show</th><th>Start</th><th>End</th><th>Status</th><th></th></tr></thead>
      <tbody>
        {rows.length === 0 && <tr><td colSpan={5} style={{ color: 'var(--muted)' }}>{empty}</td></tr>}
        {rows.map((w) => (
          <tr key={w.id} {...rowLink(() => onEdit(w))}>
            <td><b>{w.attraction.name}</b>{repeated?.has(w.id) && <span className="tag-off" style={{ marginLeft: 8 }}>Listed twice</span>}</td>
            <td>{w.start}</td>
            <td>{w.end}</td>
            <td><span className={`pill-status ${w.status}`}>{statusText(w.status)}</span></td>
            <td style={{ whiteSpace: 'nowrap', textAlign: 'right' }}>
              <button className="tbtn" onClick={() => onEdit(w)}>Edit</button>{' '}
              <button className="tbtn danger" onClick={() => onRemove(w)}>Delete</button>
            </td>
          </tr>
        ))}
      </tbody>
    </table>
  );
}
