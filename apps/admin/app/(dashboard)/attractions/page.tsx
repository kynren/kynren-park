'use client';

import { SectionSelect } from '../../../components/SectionSelect';
import { whereLabel } from '../../../lib/sections';
import { useCallback, useEffect, useState } from 'react';
import { api, apiUpload, friendlyError } from '../../../lib/api';
import { uploadToast } from '../../../lib/toast';
import { usePaged, Pager } from '../../../components/Pager';
import { confirmDelete } from '../../../lib/confirm';
import { QrButton } from '../../../components/QrButton';
import { GalleryEditor } from '../../../components/GalleryEditor';
import { ImageField } from '../../../components/ImageField';
import { VideoListEditor, type ShowVideo } from '../../../components/VideoListEditor';
import { Drawer } from '../../../components/Drawer';
import { rowLink } from '../../../lib/rowlink';
import { useTableFilter, optionsFrom } from '../../../lib/tableFilter';
import { TableToolbar, NoMatches } from '../../../components/TableToolbar';

interface Poi { id: string; name: string; type: string }
interface Attraction {
  id: string; name: string; slug: string; category: string; tagline: string | null; synopsis: string;
  durationMins: number; heroImage: string | null; images: string[]; videos?: ShowVideo[]; wheelchairAccessible: boolean; hasAudioDescription: boolean;
  hasCaptioning: boolean; hasBSL: boolean; sensoryNotes: string | null; sortOrder: number; active: boolean;
  poiId: string | null; insidePoiId?: string | null; sensoryLevel?: string | null; loudMoments?: string | null; covered?: boolean; canOverlap?: boolean;
}

/** How intense it is, for guests who need a calmer day (the app's sensory map and "What suits me"). */
const SENSORY_LEVELS: [string, string, string][] = [
  ['', 'Not said', ''],
  ['calm', 'Calm', 'Quiet, gentle: fine for guests who find noise and crowds hard'],
  ['lively', 'Lively', 'Music, cheering and crowds, but no sudden bangs'],
  ['loud', 'Loud', 'Sudden loud moments: cannons, fireworks, explosions'],
];

const CATEGORIES: [string, string][] = [
  ['BIRDS', 'Birds of prey'], ['HORSE', 'Horsemanship'], ['LAKE', 'Lakeside show'],
  ['VIKINGS', 'Vikings'], ['MAZE', 'Maze'], ['EVENING_SHOW', 'Evening show'], ['OTHER', 'Other'],
];
const catLabel = (c: string) => CATEGORIES.find(([k]) => k === c)?.[1] ?? c;

const EMPTY = {
  name: '', category: 'OTHER', tagline: '', synopsis: '', durationMins: 30, heroImage: '', images: [] as string[], videos: [] as ShowVideo[],
  wheelchairAccessible: true, hasAudioDescription: false, hasCaptioning: false, hasBSL: false,
  sensoryNotes: '', sortOrder: 0, active: true, poiId: '', insidePoiId: '', sensoryLevel: '', loudMoments: '', covered: false, canOverlap: false,
};
type Form = typeof EMPTY & { id?: string };

export default function AttractionsAdmin() {
  const [rows, setRows] = useState<Attraction[]>([]);
  const [pois, setPois] = useState<Poi[]>([]);
  const [form, setForm] = useState<Form | null>(null);
  const [error, setError] = useState('');
  const tf = useTableFilter('attractions', rows, {
    search: (a) => [a.name, a.tagline, catLabel(a.category), a.synopsis],
    filters: [
      { key: 'category', label: 'All categories', options: CATEGORIES.map(([value, label]) => ({ value, label })), get: (a) => a.category },
      { key: 'status', label: 'Any status', options: [{ value: 'on', label: 'Visible' }, { value: 'off', label: 'Hidden' }], get: (a) => (a.active ? 'on' : 'off') },
      { key: 'map', label: 'On map or not', options: [{ value: 'yes', label: 'On the map' }, { value: 'no', label: 'Not on the map' }], get: (a) => (a.poiId || a.insidePoiId ? 'yes' : 'no') },
    ],
  });
  const { page, setPage, totalPages, pageRows, total, start, end } = usePaged(tf.rows, 10, tf.key);

  const load = useCallback(() => {
    api<Attraction[]>('/admin/attractions').then(setRows).catch((e) => setError(friendlyError(e, 'Could not load attractions.')));
    api<Poi[]>('/admin/pois').then(setPois).catch(() => undefined);
  }, []);
  useEffect(load, [load]);

  function openNew() { setForm({ ...EMPTY, sortOrder: rows.length }); setError(''); }
  function openEdit(a: Attraction) {
    setForm({
      id: a.id, name: a.name, category: a.category, tagline: a.tagline ?? '', synopsis: a.synopsis,
      durationMins: a.durationMins, heroImage: a.heroImage ?? '', images: a.images ?? [], videos: a.videos ?? [], wheelchairAccessible: a.wheelchairAccessible,
      hasAudioDescription: a.hasAudioDescription, hasCaptioning: a.hasCaptioning, hasBSL: a.hasBSL,
      sensoryNotes: a.sensoryNotes ?? '', sortOrder: a.sortOrder, active: a.active, poiId: a.poiId ?? '', insidePoiId: a.insidePoiId ?? '',
      sensoryLevel: a.sensoryLevel ?? '', loudMoments: a.loudMoments ?? '', covered: a.covered ?? false, canOverlap: a.canOverlap ?? false,
    });
    setError('');
  }

  async function save() {
    if (!form) return;
    if (!form.name.trim()) { setError('Name is required.'); return; }
    const body = { ...form, poiId: form.poiId || null, insidePoiId: form.insidePoiId || null, sensoryLevel: form.sensoryLevel || null };
    const t = uploadToast('Saving attraction…');
    try {
      if (form.id) await apiUpload(`/admin/attractions/${form.id}`, body, { method: 'PATCH', onProgress: (p) => t.progress(p) });
      else await apiUpload('/admin/attractions', body, { method: 'POST', onProgress: (p) => t.progress(p) });
      t.success('Attraction saved');
      setForm(null); load();
    } catch (e) { t.error(friendlyError(e, 'Save failed.')); setError(friendlyError(e, 'Save failed.')); }
  }

  async function remove(a: Attraction) {
    if (!(await confirmDelete(`Remove “${a.name}”? Guests will no longer see it.`))) return;
    await api(`/admin/attractions/${a.id}`, { method: 'DELETE' }).catch(() => undefined);
    load();
  }

  return (
    <div>
      <div className="page-actions" style={{ marginTop: 0 }}>
        <div>
          <h1>Attractions</h1>
          <p className="subtitle" style={{ margin: 0 }}>The experiences shown across the app. The featured image appears in lists, on the map and the attraction page.</p>
        </div>
        <button className="primary" onClick={openNew}>+ Add attraction</button>
      </div>
      {error && !form && <div className="error">{error}</div>}

      <TableToolbar f={tf} placeholder="Search attractions…" noun="attractions" />
      <table className="dtable">
        <thead><tr><th></th><th>Name</th><th>Category</th><th>Duration</th><th>Map pin</th><th>Status</th><th></th></tr></thead>
        <tbody>
          {rows.length === 0 && <tr><td colSpan={7} style={{ color: 'var(--muted)' }}>No attractions yet.</td></tr>}
          {rows.length > 0 && tf.rows.length === 0 && <NoMatches colSpan={7} onClear={tf.clear} />}
          {pageRows.map((a) => (
            <tr key={a.id} {...rowLink(() => openEdit(a), a.active ? '' : 'rowdim')}>
              <td>
                <div className="mediabox" style={{ width: 52, height: 40, borderRadius: 8 }}>
                  {a.heroImage ? <img src={a.heroImage} alt="" /> : <span style={{ fontSize: 16 }}>🎭</span>}
                </div>
              </td>
              <td><b>{a.name}</b>{a.tagline ? <div style={{ color: 'var(--muted)', fontSize: 12 }}>{a.tagline}</div> : null}</td>
              <td>{catLabel(a.category)}</td>
              <td>{a.durationMins} min</td>
              <td>{a.poiId ? <span className="tag-on">Linked</span> : a.insidePoiId ? <span className="tag-on">{whereLabel(a, pois)}</span> : <span className="tag-off">—</span>}</td>
              <td>{a.active ? <span className="tag-on">Active</span> : <span className="tag-off">Hidden</span>}</td>
              <td style={{ whiteSpace: 'nowrap', textAlign: 'right' }}>
                <QrButton type="attraction" id={a.id} label={a.name} />{' '}
                <button className="tbtn" onClick={() => openEdit(a)}>Edit</button>{' '}
                <button className="tbtn danger" onClick={() => remove(a)}>Remove</button>
              </td>
            </tr>
          ))}
        </tbody>
      </table>
      <Pager page={page} setPage={setPage} totalPages={totalPages} total={total} start={start} end={end} />

      {form && (
        <Drawer onClose={() => setForm(null)} width={620}>
            <h2>{form.id ? 'Edit attraction' : 'Add attraction'}</h2>

            {/* Featured image */}
            <div className="form-row full">
              <ImageField label="Featured image" value={form.heroImage} onChange={(u) => setForm({ ...form, heroImage: u })} onError={setError}
                width={132} height={90} hint="Populates lists, the map pin and the attraction page. Large photos are resized automatically." empty="🎭" />
            </div>

            <div className="form-row full" style={{ marginTop: 12 }}>
              <GalleryEditor images={form.images} onChange={(next) => setForm({ ...form, images: next })} />
            </div>

            <div className="form-row full" style={{ marginTop: 12 }}>
              <VideoListEditor videos={form.videos} onChange={(next) => setForm((f) => (f ? { ...f, videos: next } : f))} onError={setError} />
            </div>

            <div className="form-grid" style={{ marginTop: 12 }}>
              <div className="form-row"><label>Name *</label><input value={form.name} onChange={(e) => setForm({ ...form, name: e.target.value })} /></div>
              <div className="form-row"><label>Category</label>
                <select value={form.category} onChange={(e) => setForm({ ...form, category: e.target.value })}>
                  {CATEGORIES.map(([k, l]) => <option key={k} value={k}>{l}</option>)}
                </select>
              </div>
              <div className="form-row full"><label>Tagline</label><input value={form.tagline} onChange={(e) => setForm({ ...form, tagline: e.target.value })} placeholder="A one-line hook" /></div>
              <div className="form-row full"><label>Synopsis</label><textarea value={form.synopsis} onChange={(e) => setForm({ ...form, synopsis: e.target.value })} /></div>
              <div className="form-row"><label>Duration (mins)</label><input type="number" value={form.durationMins} onChange={(e) => setForm({ ...form, durationMins: Number(e.target.value) })} /></div>
              <div className="form-row"><label>Map location (POI)</label>
                <select value={form.poiId} disabled={!!form.insidePoiId} onChange={(e) => setForm({ ...form, poiId: e.target.value })}>
                  <option value="">— none —</option>
                  {pois.filter((p) => p.type === 'ATTRACTION' || !p.type).map((p) => <option key={p.id} value={p.id}>{p.name}</option>)}
                </select>
              </div>
              <SectionSelect pins={pois} value={form.insidePoiId} hasOwnPin={!!form.poiId} onChange={(v) => setForm({ ...form, insidePoiId: v })} />
              <div className="form-row full"><label className="checkline"><input type="checkbox" checked={form.canOverlap} onChange={(e) => setForm({ ...form, canOverlap: e.target.checked })} /> Overlapping show: can run alongside any other show</label></div>
              <div className="form-row"><label>Sort order</label><input type="number" value={form.sortOrder} onChange={(e) => setForm({ ...form, sortOrder: Number(e.target.value) })} /></div>
              <div className="form-row"><label className="checkline"><input type="checkbox" checked={form.active} onChange={(e) => setForm({ ...form, active: e.target.checked })} /> Visible in app</label></div>
            </div>

            <div style={{ marginTop: 14, borderTop: '1px solid var(--line)', paddingTop: 12 }}>
              <label style={{ fontWeight: 600, fontSize: 13 }}>Accessibility</label>
              <div style={{ display: 'flex', gap: 16, flexWrap: 'wrap', marginTop: 8 }}>
                <label className="checkline"><input type="checkbox" checked={form.wheelchairAccessible} onChange={(e) => setForm({ ...form, wheelchairAccessible: e.target.checked })} /> Wheelchair accessible</label>
                <label className="checkline"><input type="checkbox" checked={form.hasAudioDescription} onChange={(e) => setForm({ ...form, hasAudioDescription: e.target.checked })} /> Audio description</label>
                <label className="checkline"><input type="checkbox" checked={form.hasCaptioning} onChange={(e) => setForm({ ...form, hasCaptioning: e.target.checked })} /> Captioning</label>
                <label className="checkline"><input type="checkbox" checked={form.hasBSL} onChange={(e) => setForm({ ...form, hasBSL: e.target.checked })} /> BSL</label>
              </div>
              <div className="form-row full" style={{ marginTop: 10 }}><label>Sensory notes</label><input value={form.sensoryNotes} onChange={(e) => setForm({ ...form, sensoryNotes: e.target.value })} placeholder="e.g. loud effects, strobe lighting" /></div>
              <div className="form-grid" style={{ marginTop: 10 }}>
                <div className="form-row"><label>How intense is it?</label>
                  <select value={form.sensoryLevel} onChange={(e) => setForm({ ...form, sensoryLevel: e.target.value })}>
                    {SENSORY_LEVELS.map(([k, label]) => <option key={k} value={k}>{label}</option>)}
                  </select>
                  {SENSORY_LEVELS.find(([k]) => k === form.sensoryLevel)?.[2] && <span className="hint">{SENSORY_LEVELS.find(([k]) => k === form.sensoryLevel)![2]}</span>}
                </div>
                <div className="form-row"><label>When the loud moments come</label><input value={form.loudMoments} maxLength={500} onChange={(e) => setForm({ ...form, loudMoments: e.target.value })} placeholder="e.g. cannon fire at the start; fireworks at the end" /></div>
              </div>
              <span className="hint">Shown on the app's sensory map, so guests who find noise hard can plan around it.</span>
              <div className="form-row full" style={{ marginTop: 10 }}>
                <label className="checkline"><input type="checkbox" checked={form.covered} onChange={(e) => setForm({ ...form, covered: e.target.checked })} /> Under cover or indoors</label>
                <span className="hint">When rain is forecast, the app suggests the attractions that are under cover.</span>
              </div>
            </div>

            {error && <div className="error">{error}</div>}
            <div className="modal-foot">
              <button className="btn-ghost" onClick={() => setForm(null)}>Cancel</button>
              <button className="primary" onClick={save}>{form.id ? 'Save changes' : 'Create'}</button>
            </div>
          </Drawer>
      )}
    </div>
  );
}
