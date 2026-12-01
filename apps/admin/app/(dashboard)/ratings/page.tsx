'use client';

import { useCallback, useEffect, useState } from 'react';
import { api, friendlyError } from '../../../lib/api';
import { Drawer } from '../../../components/Drawer';
import { rowLink } from '../../../lib/rowlink';
import { useTableFilter } from '../../../lib/tableFilter';
import { TableToolbar, NoMatches } from '../../../components/TableToolbar';
import { KIND_LABEL, starsText, type RatingComment, type RatingsReport, type RatingRow } from '../../../lib/ratings';

const PERIODS: [number, string][] = [[7, 'Last 7 days'], [30, 'Last 30 days'], [90, 'Last 90 days'], [365, 'Last year']];

export default function RatingsPage() {
  const [days, setDays] = useState(30);
  const [report, setReport] = useState<RatingsReport | null>(null);
  const [error, setError] = useState('');
  const [open, setOpen] = useState<RatingRow | null>(null);
  const [comments, setComments] = useState<RatingComment[] | null>(null);

  const load = useCallback(async (d: number) => {
    try { setReport(await api<RatingsReport>(`/admin/guest/ratings?days=${d}`)); setError(''); }
    catch (e) { setError(friendlyError(e, 'Could not load the ratings.')); }
  }, []);
  useEffect(() => { load(days); }, [days, load]);

  const rows = report?.summary ?? [];
  const tf = useTableFilter('ratings', rows, {
    search: (r) => [r.name],
    filters: [{ key: 'kind', label: 'What', options: Object.entries(KIND_LABEL).map(([value, label]) => ({ value, label })), get: (r) => r.kind }],
  });

  async function openRow(r: RatingRow) {
    setOpen(r); setComments(null);
    try { setComments(await api<RatingComment[]>(`/admin/guest/ratings/comments?days=${days}&kind=${r.kind}&targetId=${encodeURIComponent(r.targetId)}`)); }
    catch { setComments([]); }
  }

  const visit = rows.find((r) => r.kind === 'visit');
  const total = rows.reduce((a, r) => a + r.count, 0);

  return (
    <div>
      <div className="page-actions" style={{ marginTop: 0 }}>
        <div>
          <h1>Guest ratings</h1>
          <p className="subtitle" style={{ margin: 0 }}>What guests thought of the shows, the restaurants and their whole visit, rated in the app. Only staff see these; ratings are not tied to any guest.</p>
        </div>
        <select value={days} onChange={(e) => setDays(Number(e.target.value))} aria-label="Period">
          {PERIODS.map(([d, l]) => <option key={d} value={d}>{l}</option>)}
        </select>
      </div>
      {error && <div className="error">{error}</div>}

      <div className="kv" style={{ marginBottom: 16 }}>
        <div className="cell"><div className="n">{total}</div><div className="l">Ratings</div></div>
        <div className="cell"><div className="n">{visit ? `${visit.average} ★` : '—'}</div><div className="l">The whole visit{visit ? ` · ${visit.count} rating${visit.count === 1 ? '' : 's'}` : ''}</div></div>
        <div className="cell"><div className="n">{report?.recommend ? `${Math.round((report.recommend.yes / report.recommend.answered) * 100)}%` : '—'}</div><div className="l">Would recommend the park{report?.recommend ? ` · ${report.recommend.answered} answered` : ''}</div></div>
      </div>

      <TableToolbar f={tf} placeholder="Search…" noun="rated" />
      <table className="dtable">
        <thead><tr><th>What</th><th>Average</th><th>Ratings</th><th>Stars (1 → 5)</th><th>Comments</th></tr></thead>
        <tbody>
          {report && rows.length === 0 && <tr><td colSpan={5} style={{ color: 'var(--muted)' }}>No ratings in this period yet. Guests are asked after a show they planned, and at the end of their day.</td></tr>}
          {rows.length > 0 && tf.rows.length === 0 && <NoMatches colSpan={5} onClear={tf.clear} />}
          {tf.rows.map((r) => (
            <tr key={`${r.kind}:${r.targetId}`} {...rowLink(() => openRow(r))}>
              <td><b>{r.name}</b><div style={{ color: 'var(--muted)', fontSize: 11.5 }}>{KIND_LABEL[r.kind] ?? r.kind}</div></td>
              <td style={{ whiteSpace: 'nowrap' }}><b>{r.average}</b> <span style={{ color: 'var(--warn)' }}>{starsText(r.average)}</span></td>
              <td>{r.count}</td>
              <td><StarBars stars={r.stars} /></td>
              <td>{r.comments}</td>
            </tr>
          ))}
        </tbody>
      </table>

      {open && (
        <Drawer onClose={() => setOpen(null)} width={560} label="Comments">
          <h2 style={{ marginBottom: 4 }}>{open.name}</h2>
          <p className="hint" style={{ marginTop: 0 }}>{open.average} ★ from {open.count} rating{open.count === 1 ? '' : 's'} · {PERIODS.find(([d]) => d === days)?.[1].toLowerCase()}</p>
          <StarBars stars={open.stars} wide />
          <div className="fsec">
            <span className="fsec-title">What guests wrote</span>
            {comments === null ? <p className="hint">Loading…</p> : comments.length === 0 ? <p className="hint">No comments, only stars.</p> : (
              <ul className="ratingcomments">
                {comments.map((c) => (
                  <li key={c.id}>
                    <div className="rc-head"><span style={{ color: 'var(--warn)' }}>{'★'.repeat(c.stars)}{'☆'.repeat(5 - c.stars)}</span> <span className="hint" style={{ margin: 0 }}>{new Date(`${c.date}T12:00:00Z`).toLocaleDateString('en-GB', { day: 'numeric', month: 'short' })}{c.recommend === true ? ' · would recommend' : c.recommend === false ? ' · would not recommend' : ''}</span></div>
                    <div>{c.comment}</div>
                  </li>
                ))}
              </ul>
            )}
          </div>
        </Drawer>
      )}
    </div>
  );
}

function StarBars({ stars, wide }: { stars: number[]; wide?: boolean }) {
  const max = Math.max(1, ...stars);
  return (
    <div className={`starbars ${wide ? 'wide' : ''}`} aria-label={stars.map((n, i) => `${i + 1} star: ${n}`).join(', ')}>
      {stars.map((n, i) => <span key={i} title={`${i + 1} ★: ${n}`} style={{ height: `${Math.max(6, (n / max) * 100)}%`, opacity: n ? 1 : 0.25 }} />)}
    </div>
  );
}
