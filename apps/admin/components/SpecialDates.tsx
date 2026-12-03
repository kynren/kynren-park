'use client';

import { useCallback, useEffect, useState } from 'react';
import { api, friendlyError } from '../lib/api';
import { confirmDelete } from '../lib/confirm';
import { todayUk } from '../lib/dates';
import { clashesWith, dayName, longDate, type ShowTime } from '../lib/programme';
import type { Shows } from '../lib/useShows';
import { Drawer } from './Drawer';
import { OverlapField } from './OverlapField';
import { ProgrammeTable } from './ProgrammeTable';
import { ShowTimeFields, type ShowTimeForm } from './ShowTimeFields';

interface Summary { date: string; label: string | null; shows: number }
interface Day { date: string; special: boolean; label: string | null; slots: ShowTime[] }
type Form = ShowTimeForm & { id?: string; overlap?: boolean };
const weekdayOf = (ymd: string) => dayName(new Date(`${ymd}T00:00:00.000Z`).getUTCDay());

/** Single dates with shows and times of their own, used instead of the weekly programme. */
export function SpecialDates({ shows }: { shows: Shows }) {
  const attractions = shows.shows;
  const [list, setList] = useState<Summary[]>([]);
  const [date, setDate] = useState(todayUk);
  const [day, setDay] = useState<Day | null>(null);
  const [label, setLabel] = useState('');
  const [form, setForm] = useState<Form | null>(null);
  const [error, setError] = useState('');

  const loadList = useCallback(() => api<Summary[]>('/admin/special-days').then(setList).catch(() => setError('Could not load the special dates.')), []);
  const loadDay = useCallback((d: string) => api<Day>(`/admin/special-days/${d}`).then(setDay).catch(() => setError('Could not load that date.')), []);
  useEffect(() => { loadList(); }, [loadList]);
  useEffect(() => { setDay(null); setLabel(''); if (date) loadDay(date); }, [date, loadDay]);

  async function run(work: () => Promise<unknown>): Promise<boolean> {
    setError('');
    try {
      await work();
      await Promise.all([loadList(), loadDay(date)]);
      return true;
    } catch (e) {
      setError(friendlyError(e, 'Save failed.'));
      return false;
    }
  }

  const make = (from: 'weekly' | 'empty') => run(() => api('/admin/special-days', { method: 'POST', body: JSON.stringify({ date, from, label }) }));

  async function save() {
    if (!form) return;
    if (!form.attractionId) { setError('Pick a show.'); return; }
    const body = JSON.stringify({ attractionId: form.attractionId, start: form.start, end: form.end, status: form.status });
    if (form.overlap !== undefined && form.overlap !== shows.overlaps(form.attractionId) && !(await shows.setOverlap(form.attractionId, form.overlap))) {
      setError('Could not save the overlapping setting.');
      return;
    }
    const ok = await run(() => api(form.id ? `/admin/special-day-slots/${form.id}` : `/admin/special-days/${date}/slots`, { method: form.id ? 'PATCH' : 'POST', body }));
    if (ok) setForm(null);
  }

  async function remove(s: ShowTime) {
    if (!(await confirmDelete(`Delete the ${s.start} ${s.attraction.name} show on ${longDate(date)}?`))) return;
    await run(() => api(`/admin/special-day-slots/${s.id}`, { method: 'DELETE' }));
  }

  async function backToWeekly() {
    if (!(await confirmDelete(`Remove the special programme for ${longDate(date)}? That date goes back to the usual ${weekdayOf(date)} shows.`))) return;
    await run(() => api(`/admin/special-days/${date}`, { method: 'DELETE' }));
  }

  const upcoming = list.filter((d) => d.date >= todayUk());
  const formOverlap = form ? form.overlap ?? shows.overlaps(form.attractionId) : false;
  const clashes = form && !formOverlap
    ? clashesWith((day?.slots ?? []).filter((s) => s.id !== form.id), form, (id) => id !== form.attractionId && shows.overlaps(id)).map((c) => ({ name: c.attraction.name, start: c.start, end: c.end }))
    : [];

  return (
    <div>
      <div style={{ display: 'flex', gap: 10, flexWrap: 'wrap', alignItems: 'center', marginBottom: 12 }}>
        <label htmlFor="special-date" style={{ fontWeight: 600 }}>Date</label>
        <input id="special-date" type="date" value={date} onChange={(e) => setDate(e.target.value)} />
        {upcoming.map((d) => (
          <button key={d.date} className={`systab ${d.date === date ? 'active' : ''}`} onClick={() => setDate(d.date)}>
            {longDate(d.date)}{d.label ? ` · ${d.label}` : ''}<span style={{ opacity: 0.7 }}> · {d.shows || 'no shows'}</span>
          </button>
        ))}
      </div>
      {error && !form && <div className="error">{error}</div>}
      {shows.error && !form && <div className="error">{shows.error}</div>}

      {day && !day.special && (
        <div className="editcard">
          <h3 style={{ marginTop: 0 }}>{longDate(date)} follows the usual {weekdayOf(date)} programme</h3>
          <p className="hint">Give this date its own shows and times. The weekly programme and other dates stay as they are.</p>
          <div className="form-row"><label htmlFor="special-label">Name (optional)</label><input id="special-label" value={label} onChange={(e) => setLabel(e.target.value)} placeholder="Bank holiday, Christmas…" /></div>
          <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap', marginTop: 12 }}>
            <button className="primary" onClick={() => make('weekly')}>Start from the usual {weekdayOf(date)} shows</button>
            <button className="btn-ghost" onClick={() => make('empty')}>Start with no shows</button>
          </div>
        </div>
      )}

      {day?.special && (
        <>
          <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: 10, flexWrap: 'wrap', marginBottom: 10 }}>
            <div>
              <h3 style={{ margin: 0 }}>{longDate(date)}{day.label ? ` · ${day.label}` : ''}</h3>
              <p className="hint" style={{ margin: '4px 0 0' }}>This date has its own programme. The weekly one is not used on it.</p>
            </div>
            <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
              <button className="tbtn danger" onClick={backToWeekly}>Back to the weekly programme</button>
              <button className="primary" onClick={() => { setForm({ attractionId: attractions[0]?.id ?? '', start: '11:00', end: '11:30', status: 'SCHEDULED' }); setError(''); }}>+ Add show</button>
            </div>
          </div>
          <ProgrammeTable rows={day.slots} shows={shows} empty="No shows on this date. Guests see an empty programme." onRemove={remove}
            onEdit={(s) => { setForm({ id: s.id, attractionId: s.attraction.id, start: s.start, end: s.end, status: s.status }); setError(''); }} />
        </>
      )}

      {form && (
        <Drawer onClose={() => setForm(null)} width={520}>
          <h2>{form.id ? 'Edit show' : 'Add show'} · {longDate(date)}</h2>
          <div className="form-grid">
            <ShowTimeFields form={form} attractions={attractions} lockShow={!!form.id} onChange={(patch) => setForm({ ...form, ...patch, ...(patch.attractionId ? { overlap: undefined } : {}) })} />
            <OverlapField checked={formOverlap} clashes={clashes} onChange={(overlap) => setForm({ ...form, overlap })} />
          </div>
          <p className="hint">Only this date changes.</p>
          {error && <div className="error">{error}</div>}
          <div className="modal-foot">
            <button className="btn-ghost" onClick={() => setForm(null)}>Cancel</button>
            <button className="primary" onClick={save}>{form.id ? 'Save changes' : 'Add'}</button>
          </div>
        </Drawer>
      )}
    </div>
  );
}
