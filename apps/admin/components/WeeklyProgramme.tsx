'use client';

import { useCallback, useEffect, useMemo, useState } from 'react';
import { api, friendlyError } from '../lib/api';
import { confirmDelete } from '../lib/confirm';
import { clashesWith, dayName, daysWith, listDays, repeatedIds, WEEKDAYS, type WeeklyTime } from '../lib/programme';
import type { Shows } from '../lib/useShows';
import { DayChips } from './DayChips';
import { Drawer } from './Drawer';
import { OverlapField } from './OverlapField';
import { ProgrammeTable } from './ProgrammeTable';
import { ShowTimeFields, type ShowTimeForm } from './ShowTimeFields';

/** `overlap` is set only once staff touch the box; until then the show's own setting is shown. */
type Form = ShowTimeForm & { id?: string; days: number[]; was: number[]; overlap?: boolean };
const EMPTY: ShowTimeForm = { attractionId: '', start: '11:00', end: '11:30', status: 'SCHEDULED' };

/** The pattern that repeats every week: shows by day of the week. */
export function WeeklyProgramme({ shows }: { shows: Shows }) {
  const attractions = shows.shows;
  const [weekly, setWeekly] = useState<WeeklyTime[]>([]);
  const [dow, setDow] = useState<number>(() => new Date().getDay());
  const [form, setForm] = useState<Form | null>(null);
  const [copyTo, setCopyTo] = useState<number[] | null>(null);
  const [error, setError] = useState('');
  const [note, setNote] = useState('');

  const load = useCallback(() => api<WeeklyTime[]>('/admin/weekly-sessions').then(setWeekly).catch(() => setError('Could not load the schedule.')), []);
  useEffect(() => { load(); }, [load]);

  const rows = useMemo(() => weekly.filter((w) => w.dayOfWeek === dow).sort((a, b) => a.start.localeCompare(b.start)), [weekly, dow]);
  const repeated = useMemo(() => repeatedIds(rows), [rows]);
  const repeatsAll = useMemo(() => WEEKDAYS.reduce((n, [d]) => n + repeatedIds(weekly.filter((w) => w.dayOfWeek === d)).size, 0), [weekly]);

  function openNew() { setForm({ ...EMPTY, attractionId: attractions[0]?.id ?? '', days: [dow], was: [] }); setError(''); setNote(''); }
  function openEdit(w: WeeklyTime) {
    const days = daysWith(weekly, w.attraction.id, w.start);
    setForm({ id: w.id, attractionId: w.attraction.id, start: w.start, end: w.end, status: w.status, days, was: days });
    setError(''); setNote('');
  }

  /** Runs a change, reloads, and says what happened; false when it failed. */
  async function run(work: () => Promise<string>): Promise<boolean> {
    setError(''); setNote('');
    try {
      const said = await work();
      await load();
      setNote(said);
      return true;
    } catch (e) {
      setError(friendlyError(e, 'Save failed.'));
      return false;
    }
  }

  async function save() {
    if (!form) return;
    if (!form.attractionId) { setError('Pick a show.'); return; }
    if (form.days.length === 0) { setError('Pick at least one day of the week.'); return; }
    const body = JSON.stringify({ attractionId: form.attractionId, days: form.days, start: form.start, end: form.end, status: form.status });
    if (form.overlap !== undefined && form.overlap !== shows.overlaps(form.attractionId) && !(await shows.setOverlap(form.attractionId, form.overlap))) {
      setError('Could not save the overlapping setting.');
      return;
    }
    const ok = await run(async () => {
      const r = await api<{ created: number; updated: number; removed?: number }>(form.id ? `/admin/weekly-sessions/${form.id}` : '/admin/weekly-sessions', { method: form.id ? 'PATCH' : 'POST', body });
      const parts = [r.created ? `added on ${r.created} day${r.created === 1 ? '' : 's'}` : '', r.updated ? `updated on ${r.updated}` : '', r.removed ? `removed from ${r.removed}` : ''].filter(Boolean);
      return `Saved: ${parts.join(', ') || 'no change'}.`;
    });
    if (ok) setForm(null);
  }

  async function remove(w: WeeklyTime) {
    if (!(await confirmDelete(`Delete the ${w.start} ${w.attraction.name} session on ${dayName(w.dayOfWeek)}?`))) return;
    await run(async () => { await api(`/admin/weekly-sessions/${w.id}`, { method: 'DELETE' }); return 'Deleted.'; });
  }

  async function copy() {
    if (!copyTo?.length) { setError('Pick the days to copy to.'); return; }
    if (!(await confirmDelete(`Replace the programme on ${listDays(copyTo)} with ${dayName(dow)}’s? Their current shows are replaced.`))) return;
    const ok = await run(async () => {
      const r = await api<{ days: number }>('/admin/weekly-sessions/copy', { method: 'POST', body: JSON.stringify({ from: dow, to: copyTo }) });
      return `${dayName(dow)}’s programme is now on ${r.days} other day${r.days === 1 ? '' : 's'}.`;
    });
    if (ok) setCopyTo(null);
  }

  async function removeRepeats() {
    if (!(await confirmDelete(`Remove ${repeatsAll} repeated line${repeatsAll === 1 ? '' : 's'}? Where a show is listed twice at the same start time, the one added last is kept.`))) return;
    await run(async () => {
      const r = await api<{ removed: number }>('/admin/weekly-sessions/remove-repeats', { method: 'POST', body: '{}' });
      return `Removed ${r.removed} repeated line${r.removed === 1 ? '' : 's'}.`;
    });
  }

  const leaving = form?.id ? form.was.filter((d) => !form.days.includes(d)) : [];
  const formOverlap = form ? form.overlap ?? shows.overlaps(form.attractionId) : false;
  // other shows the times being saved run into, on any of the ticked days, each named once with its days
  const clashes = new Map<string, { name: string; start: string; end: string; days: number[] }>();
  if (form && !formOverlap) {
    for (const day of form.days) {
      for (const c of clashesWith(weekly.filter((w) => w.dayOfWeek === day), form, (id) => id !== form.attractionId && shows.overlaps(id))) {
        const k = `${c.attraction.id} ${c.start} ${c.end}`;
        const entry = clashes.get(k) ?? { name: c.attraction.name, start: c.start, end: c.end, days: [] };
        if (!entry.days.includes(day)) entry.days.push(day);
        clashes.set(k, entry);
      }
    }
  }

  return (
    <div>
      <div style={{ display: 'flex', justifyContent: 'space-between', gap: 10, flexWrap: 'wrap', margin: '0 0 16px' }}>
        <div style={{ display: 'flex', gap: 6, flexWrap: 'wrap' }}>
          {WEEKDAYS.map(([n, label]) => {
            const count = weekly.filter((w) => w.dayOfWeek === n).length;
            return (
              <button key={n} className={`systab ${dow === n ? 'active' : ''}`} onClick={() => { setDow(n); setNote(''); }}>
                {label}{count > 0 && <span style={{ opacity: 0.7 }}> · {count}</span>}
              </button>
            );
          })}
        </div>
        <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
          <button className="btn-ghost" disabled={rows.length === 0} onClick={() => { setCopyTo([]); setError(''); setNote(''); }}>Copy {dayName(dow)} to other days</button>
          <button className="primary" onClick={openNew}>+ Add session</button>
        </div>
      </div>
      {error && !form && !copyTo && <div className="error">{error}</div>}
      {shows.error && !form && <div className="error">{shows.error}</div>}
      {note && <div className="hint" role="status" style={{ marginBottom: 10 }}>{note}</div>}
      {repeatsAll > 0 && (
        <div className="error" style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: 12, flexWrap: 'wrap' }}>
          <span>{repeatsAll} show time{repeatsAll === 1 ? ' is' : 's are'} listed twice in the week, so guests see {repeatsAll === 1 ? 'it' : 'them'} twice.</span>
          <button className="tbtn danger" onClick={removeRepeats}>Remove repeats</button>
        </div>
      )}

      <ProgrammeTable rows={rows} repeated={repeated} shows={shows} empty={`No sessions on ${dayName(dow)} yet.`} onEdit={openEdit} onRemove={remove} />

      {form && (
        <Drawer onClose={() => setForm(null)} width={520}>
          <h2>{form.id ? 'Edit session' : 'Add session'}</h2>
          <div className="form-grid">
            <ShowTimeFields form={form} attractions={attractions} lockShow={!!form.id} onChange={(patch) => setForm({ ...form, ...patch, ...(patch.attractionId ? { overlap: undefined } : {}) })} />
            <div className="form-row full"><label>Days of the week</label>
              <DayChips days={form.days} onChange={(days) => setForm({ ...form, days })} />
            </div>
            <OverlapField checked={formOverlap} clashes={[...clashes.values()]} onChange={(overlap) => setForm({ ...form, overlap })} />
          </div>
          <p className="hint">
            {form.id
              ? 'The ticked days all get these times.'
              : 'The show runs at these times every week on the ticked days. A day that already has this show at this start time is updated, not added again.'}
            {leaving.length > 0 && <b> It will be removed from {listDays(leaving)}.</b>}
          </p>
          {error && <div className="error">{error}</div>}
          <div className="modal-foot">
            <button className="btn-ghost" onClick={() => setForm(null)}>Cancel</button>
            <button className="primary" onClick={save}>{form.id ? 'Save changes' : 'Create'}</button>
          </div>
        </Drawer>
      )}

      {copyTo && (
        <Drawer onClose={() => setCopyTo(null)} width={520}>
          <h2>Copy {dayName(dow)} to other days</h2>
          <p className="hint">The days you tick get exactly {dayName(dow)}’s shows and times. What they have now is replaced.</p>
          <DayChips days={copyTo} skip={dow} onChange={setCopyTo} />
          {error && <div className="error">{error}</div>}
          <div className="modal-foot">
            <button className="btn-ghost" onClick={() => setCopyTo(null)}>Cancel</button>
            <button className="primary" disabled={copyTo.length === 0} onClick={copy}>Copy programme</button>
          </div>
        </Drawer>
      )}
    </div>
  );
}
