'use client';

import { useCallback, useEffect, useRef, useState } from 'react';
import { api, API_URL, friendlyError, getToken } from '../../../../lib/api';
import { confirmAction, confirmDelete } from '../../../../lib/confirm';
import { usePerms } from '../../../../lib/perms';
import { toastError, toastSuccess } from '../../../../lib/toast';
import { Drawer } from '../../../../components/Drawer';
import { rowLink } from '../../../../lib/rowlink';
import { useTableFilter } from '../../../../lib/tableFilter';
import { TableToolbar, NoMatches } from '../../../../components/TableToolbar';
import {
  KIND_LABEL, describeSnapshot, formatBytes,
  type DbStatus, type RestoreResult, type Snapshot, type SnapshotDetail, type SnapshotKind,
} from '../../../../lib/backups';

const when = (iso: string) => new Date(iso).toLocaleString('en-GB', { timeZone: 'Europe/London', dateStyle: 'medium', timeStyle: 'short' });

function ago(iso: string): string {
  const mins = Math.round((Date.now() - Date.parse(iso)) / 60_000);
  if (mins < 1) return 'just now';
  if (mins < 60) return `${mins} min ago`;
  const h = Math.round(mins / 60);
  if (h < 48) return `${h} hour${h === 1 ? '' : 's'} ago`;
  return `${Math.round(h / 24)} days ago`;
}

function names(list: string[], max = 6): string {
  const shown = list.slice(0, max).join(', ');
  return list.length > max ? `${shown} and ${list.length - max} more` : shown;
}

const totalRows = (counts: Record<string, number>) => Object.values(counts ?? {}).reduce((a, b) => a + (Number(b) || 0), 0);

export default function Backups() {
  const { role } = usePerms();
  const isAdmin = role === 'ADMIN';
  const [tab, setTab] = useState<'snapshots' | 'database'>('snapshots');
  const [rows, setRows] = useState<Snapshot[]>([]);
  const [loaded, setLoaded] = useState(false);
  const [db, setDb] = useState<DbStatus | null>(null);
  const [error, setError] = useState('');
  const [taking, setTaking] = useState<{ label: string } | null>(null);
  const [open, setOpen] = useState<SnapshotDetail | null>(null);
  const [openId, setOpenId] = useState<string | null>(null);
  const [busy, setBusy] = useState('');
  const [result, setResult] = useState<RestoreResult | null>(null);
  const fileInput = useRef<HTMLInputElement>(null);

  const load = useCallback(async () => {
    try {
      setRows(await api<Snapshot[]>('/admin/backups/snapshots'));
      setError('');
    } catch (e) { setError(friendlyError(e, 'Could not load the snapshots.')); }
    finally { setLoaded(true); }
    api<DbStatus>('/admin/backups/database').then(setDb).catch(() => setDb(null));
  }, []);
  useEffect(() => { load(); }, [load]);

  const tf = useTableFilter('backups', rows, {
    search: (s) => [describeSnapshot(s), s.label ?? '', s.createdBy ?? '', when(s.createdAt)],
    filters: [{ key: 'kind', label: 'Type', options: (Object.keys(KIND_LABEL) as SnapshotKind[]).map((k) => ({ value: k, label: KIND_LABEL[k] })), get: (s) => s.kind }],
  });

  async function openSnapshot(s: Snapshot) {
    setOpenId(s.id); setOpen(null); setError('');
    try { setOpen(await api<SnapshotDetail>(`/admin/backups/snapshots/${s.id}`)); }
    catch (e) { setOpenId(null); toastError(friendlyError(e, 'Could not open that snapshot.')); }
  }
  function closeSnapshot() { setOpenId(null); setOpen(null); }

  async function take() {
    if (!taking) return;
    setBusy('take');
    try {
      await api('/admin/backups/snapshots', { method: 'POST', body: JSON.stringify({ label: taking.label.trim() }) });
      setTaking(null); toastSuccess('Snapshot taken.'); load();
    } catch (e) { toastError(friendlyError(e, 'Could not take a snapshot.')); }
    finally { setBusy(''); }
  }

  async function download(s: Pick<Snapshot, 'id' | 'createdAt'>) {
    setBusy('download');
    try {
      const token = getToken();
      const res = await fetch(`${API_URL}/api/admin/backups/snapshots/${s.id}/download`, { headers: token ? { Authorization: `Bearer ${token}` } : {} });
      if (!res.ok) throw new Error('Download failed');
      const blob = await res.blob();
      const name = /filename="([^"]+)"/.exec(res.headers.get('Content-Disposition') ?? '')?.[1] ?? 'kynren-content.json';
      const a = document.createElement('a');
      a.href = URL.createObjectURL(blob); a.download = name; a.click();
      setTimeout(() => URL.revokeObjectURL(a.href), 5000);
    } catch { toastError('Could not download the snapshot.'); }
    finally { setBusy(''); }
  }

  async function restore(id: string, label: string) {
    const ok = await confirmDelete(
      `The park's content (attractions, programme, map and pins, food, shops, home screen, branding, app images and pages) goes back to ${label}. Guests' accounts, plans, favourites, orders and tickets are not touched. A safety copy of the content as it is now is taken first, so you can undo this.`,
      'Restore this snapshot?',
      { confirmLabel: 'Restore', danger: true },
    );
    if (!ok) return;
    setBusy('restore');
    try {
      const r = await api<RestoreResult>(`/admin/backups/snapshots/${id}/restore`, { method: 'POST', body: JSON.stringify({ confirm: true }) });
      setResult(r); closeSnapshot(); load();
      toastSuccess('Snapshot restored. The app picks it up on its next refresh.');
    } catch (e) { toastError(friendlyError(e, 'The restore did not happen. Nothing was changed.')); }
    finally { setBusy(''); }
  }

  async function remove(s: Snapshot) {
    if (!(await confirmDelete(`Delete the snapshot “${describeSnapshot(s)}” of ${when(s.createdAt)}? It cannot be restored afterwards.`, 'Delete snapshot?'))) return;
    setBusy('delete');
    try { await api(`/admin/backups/snapshots/${s.id}`, { method: 'DELETE' }); closeSnapshot(); load(); }
    catch (e) { toastError(friendlyError(e, 'Could not delete the snapshot.')); }
    finally { setBusy(''); }
  }

  async function upload(file: File) {
    if (!(await confirmAction(`Add “${file.name}” to the snapshots? Nothing changes in the app until you restore it.`, 'Upload a snapshot', 'Upload'))) return;
    setBusy('upload');
    try {
      await api('/admin/backups/snapshots/import', { method: 'POST', body: JSON.stringify({ file: await file.text() }) });
      toastSuccess('Snapshot uploaded. Open it to compare it with the app, then restore it if it is right.'); load();
    } catch (e) { toastError(friendlyError(e, 'That file is not a content snapshot.')); }
    finally { setBusy(''); if (fileInput.current) fileInput.current.value = ''; }
  }

  const newest = rows[0];
  const lastAuto = rows.find((r) => r.kind === 'auto' || r.kind === 'nightly');
  const safety = result ? rows.find((r) => r.id === result.safetySnapshotId) : undefined;

  return (
    <div>
      <div className="page-actions" style={{ marginTop: 0 }}>
        <p className="subtitle" style={{ margin: 0, maxWidth: 760 }}>
          Snapshots keep the park&apos;s content so it can be put back: attractions, programme, map and pins, food, shops, ticket types, home screen, branding, app images and pages. Guest data is never in a snapshot, and a restore never touches it.
        </p>
        <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
          {isAdmin && (
            <>
              <input ref={fileInput} type="file" accept="application/json,.json" hidden onChange={(e) => { const f = e.target.files?.[0]; if (f) upload(f); }} />
              <button className="tbtn" style={{ padding: '10px 14px' }} onClick={() => fileInput.current?.click()} disabled={!!busy}>Upload a snapshot</button>
            </>
          )}
          <button className="primary" onClick={() => setTaking({ label: '' })} disabled={!!busy}>Take snapshot now</button>
        </div>
      </div>

      {error && <div className="error">{error}</div>}

      {result && (
        <div className="alert ok" role="status">
          <b>Restored.</b> The app picks up the restored content on its next refresh.
          {result.hidden.length > 0 && <> Kept but hidden, because guests still use them: {names(result.hidden.map((h) => `${h.name} (${h.label.toLowerCase()})`))}.</>}
          {result.warnings.map((w) => <div key={w}>{w}</div>)}
          {isAdmin && (
            <div style={{ marginTop: 8, display: 'flex', gap: 8 }}>
              <button className="tbtn" disabled={!!busy} onClick={() => restore(result.safetySnapshotId, 'how it was just before this restore')}>Undo this restore</button>
              <button className="tbtn" onClick={() => setResult(null)}>Close</button>
            </div>
          )}
          {!safety && <div className="hint" style={{ marginTop: 6 }}>The safety copy is in the list as “Safety copy”.</div>}
        </div>
      )}

      <div className="kv" style={{ marginBottom: 16 }}>
        <div className="cell"><div className="n">{rows.length}</div><div className="l">Content snapshots kept</div></div>
        <div className="cell"><div className="n" style={{ fontSize: 17 }}>{newest ? ago(newest.createdAt) : '—'}</div><div className="l">Newest snapshot{newest ? ` · ${KIND_LABEL[newest.kind]}` : ''}</div></div>
        <div className="cell"><div className="n" style={{ fontSize: 17 }}>{lastAuto ? ago(lastAuto.createdAt) : 'Not yet'}</div><div className="l">Last automatic snapshot</div></div>
        <div className="cell">
          <div className="n" style={{ fontSize: 17 }}>{db?.latest ? ago(db.latest.takenAt) : db?.available ? 'None yet' : 'Not reported'}</div>
          <div className="l">Full database backup{db?.available && db.health !== 'ok' ? ` · ${db.health === 'late' ? 'late' : db.health === 'failed' ? 'last run failed' : 'none'}` : ''}</div>
        </div>
      </div>

      <div className="segtabs" role="tablist" aria-label="Backups" style={{ marginBottom: 14 }}>
        <button role="tab" aria-selected={tab === 'snapshots'} className={`segtab ${tab === 'snapshots' ? 'active' : ''}`} onClick={() => setTab('snapshots')}>Content snapshots</button>
        <button role="tab" aria-selected={tab === 'database'} className={`segtab ${tab === 'database' ? 'active' : ''}`} onClick={() => setTab('database')}>Full database backups</button>
      </div>

      {tab === 'snapshots' && (
        <>
          <TableToolbar f={tf} placeholder="Search snapshots…" noun="snapshots" />
          <table className="dtable">
            <thead><tr><th>Taken</th><th>Type</th><th>What</th><th>Items</th><th>Size</th></tr></thead>
            <tbody>
              {loaded && rows.length === 0 && <tr><td colSpan={5} style={{ color: 'var(--muted)' }}>No snapshots yet. One is taken automatically before the next change, every night, or now with “Take snapshot now”.</td></tr>}
              {rows.length > 0 && tf.rows.length === 0 && <NoMatches colSpan={5} onClear={tf.clear} />}
              {tf.rows.map((s) => (
                <tr key={s.id} {...rowLink(() => openSnapshot(s))}>
                  <td style={{ whiteSpace: 'nowrap' }}>{when(s.createdAt)}<div style={{ color: 'var(--muted)', fontSize: 11.5 }}>{ago(s.createdAt)}</div></td>
                  <td><span className={`pillbadge ${s.kind === 'manual' ? 'on' : s.kind === 'before-restore' ? 'park' : 'off'}`}>{KIND_LABEL[s.kind]}</span></td>
                  <td>{describeSnapshot(s)}{s.kind === 'manual' && s.createdBy && <div style={{ color: 'var(--muted)', fontSize: 11.5 }}>by {s.createdBy}</div>}</td>
                  <td>{totalRows(s.counts).toLocaleString()}</td>
                  <td>{formatBytes(s.size)}</td>
                </tr>
              ))}
            </tbody>
          </table>
          <p className="hint">
            Automatic snapshots: one before staff change anything (at most every 15 minutes) and one each night, skipped when nothing changed. They are all kept for 7 days, then one a day for 60 days. Snapshots taken by staff are kept until someone deletes them.
            {!isAdmin && ' Only admins can restore or delete a snapshot.'}
          </p>
        </>
      )}

      {tab === 'database' && <DatabaseBackups db={db} />}

      {taking && (
        <Drawer onClose={() => setTaking(null)} width={480} label="Take a snapshot">
          <h2>Take a snapshot</h2>
          <p className="hint" style={{ marginTop: 0 }}>Saves the park&apos;s content as it is right now. Useful before a big change, like a new season or a new map.</p>
          <div className="form-grid">
            <div className="form-row full"><label>Name (optional)</label>
              <input autoFocus value={taking.label} maxLength={120} placeholder="e.g. Before the 2027 season" onChange={(e) => setTaking({ label: e.target.value })} onKeyDown={(e) => { if (e.key === 'Enter') take(); }} />
            </div>
          </div>
          <div className="modal-foot">
            <button className="btn-ghost" onClick={() => setTaking(null)}>Cancel</button>
            <button className="primary" onClick={take} disabled={busy === 'take'}>{busy === 'take' ? 'Taking…' : 'Take snapshot'}</button>
          </div>
        </Drawer>
      )}

      {openId && (
        <Drawer onClose={closeSnapshot} width={600} label="Snapshot">
          {!open ? <p className="hint">Comparing with the app…</p> : (
            <>
              <h2 style={{ marginBottom: 4 }}>{describeSnapshot(open)}</h2>
              <p className="hint" style={{ marginTop: 0 }}>
                <span className={`pillbadge ${open.kind === 'manual' ? 'on' : open.kind === 'before-restore' ? 'park' : 'off'}`}>{KIND_LABEL[open.kind]}</span>{' '}
                {when(open.createdAt)}{open.createdBy ? ` · ${open.createdBy}` : ''} · {formatBytes(open.size)}
              </p>

              <div className="fsec">
                <span className="fsec-title">What restoring it would change</span>
                {open.changes.length === 0 ? (
                  <p className="hint" style={{ margin: 0 }}>Nothing: this snapshot matches the app as it is now.</p>
                ) : (
                  <ul className="snapdiff">
                    {open.changes.map((c) => (
                      <li key={c.table}>
                        <b>{c.label}</b>
                        {c.back.length > 0 && <div><span className="tag-on">Brings back {c.back.length}</span> {names(c.back)}</div>}
                        {c.removed.length > 0 && <div><span className="tag-off" style={{ color: 'var(--danger)' }}>Removes {c.removed.length}</span> {names(c.removed)}</div>}
                        {c.changed.length > 0 && <div><span className="tag-off" style={{ color: 'var(--warn)' }}>Changes {c.changed.length}</span> {names(c.changed)}</div>}
                      </li>
                    ))}
                  </ul>
                )}
                {open.changes.some((c) => c.removed.length > 0) && <p className="hint">Anything removed that guests still use (a favourite attraction, a dish on an order, a ticket type someone holds) is hidden instead, so no guest data is lost.</p>}
                {open.missingPictures > 0 && <div className="alert warn">{open.missingPictures} picture{open.missingPictures === 1 ? ' it uses is' : 's it uses are'} no longer stored and would not show.</div>}
                {!open.sameSchema && <div className="alert warn">Taken before a later app update. Anything that update added keeps its current value.</div>}
              </div>

              <div className="fsec">
                <span className="fsec-title">What is in it</span>
                <div className="snapcounts">
                  {open.tables.map((t) => <div key={t.table}><span>{t.label}</span><b>{t.rows}</b></div>)}
                </div>
              </div>

              <div className="modal-foot">
                {isAdmin && <button className="tbtn danger" onClick={() => remove(open)} disabled={!!busy}>Delete</button>}
                <span style={{ flex: 1 }} />
                <button className="tbtn" onClick={() => download(open)} disabled={!!busy}>{busy === 'download' ? 'Downloading…' : 'Download'}</button>
                {isAdmin
                  ? <button className="primary" onClick={() => restore(open.id, `the snapshot of ${when(open.createdAt)}`)} disabled={!!busy}>{busy === 'restore' ? 'Restoring…' : 'Restore this snapshot'}</button>
                  : <span className="hint" style={{ margin: 0 }}>Only admins can restore.</span>}
              </div>
            </>
          )}
        </Drawer>
      )}
    </div>
  );
}

function DatabaseBackups({ db }: { db: DbStatus | null }) {
  if (!db) return <p className="hint">Loading…</p>;
  if (!db.available) {
    return <div className="alert warn">The server is not reporting its nightly database backups to the console. The backups themselves are not affected; ask whoever runs the server to check the backup status file.</div>;
  }
  return (
    <div>
      {db.health === 'ok' && db.latest && <div className="alert ok">Last full backup {ago(db.latest.takenAt)} ({when(db.latest.takenAt)}), {formatBytes(db.latest.size)}.</div>}
      {db.health === 'late' && db.latest && <div className="alert warn">The newest full backup is from {when(db.latest.takenAt)}: more than a day old. The nightly backup may have stopped.</div>}
      {db.health === 'failed' && <div className="alert bad">The last nightly backup failed{db.lastRun ? ` (${when(db.lastRun.at)}: ${db.lastRun.message})` : ''}.</div>}
      {db.health === 'none' && <div className="alert warn">No full backups found yet.</div>}
      <table className="dtable">
        <thead><tr><th>Taken</th><th>File</th><th>Size</th></tr></thead>
        <tbody>
          {db.backups.map((b) => (
            <tr key={b.name}><td style={{ whiteSpace: 'nowrap' }}>{when(b.takenAt)}</td><td style={{ fontFamily: 'var(--mono, monospace)', fontSize: 12 }}>{b.name}</td><td>{formatBytes(b.size)}</td></tr>
          ))}
        </tbody>
      </table>
      <p className="hint">
        Every night at 02:45 the whole database, guest data included, is copied{db.encrypted ? ' and encrypted' : ''} on the server and kept {db.keepDays ?? 14} days.
        {db.encrypted && ' Only the offline key can open these copies, so they cannot be restored from here: that is a server task (see docs/BACKUPS.md).'}
        {db.offsite === false && ' They are kept on the same server, so they do not protect against losing the server itself.'}
      </p>
    </div>
  );
}
