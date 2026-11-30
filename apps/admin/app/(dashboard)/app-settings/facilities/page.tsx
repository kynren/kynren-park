'use client';

import { useCallback, useEffect, useState } from 'react';
import Link from 'next/link';
import { api, apiUpload, friendlyError } from '../../../../lib/api';
import { confirmDelete } from '../../../../lib/confirm';
import { uploadToast } from '../../../../lib/toast';
import { GalleryEditor } from '../../../../components/GalleryEditor';
import { ImageField } from '../../../../components/ImageField';
import { ImportCsvModal } from '../../../../components/ImportCsvModal';
import { QrButton } from '../../../../components/QrButton';
import { Drawer } from '../../../../components/Drawer';
import { rowLink } from '../../../../lib/rowlink';
import { useTableFilter, optionsFrom } from '../../../../lib/tableFilter';
import { TableToolbar, NoMatches } from '../../../../components/TableToolbar';
import { useFacilityCategories, PLACE_PIN_TYPES } from '../../../../lib/facilityCategories';

interface Poi {
  id: string; type: string; name: string; lat: number; lng: number; color: string | null; mapZone: string | null;
  description: string | null; image: string | null; heroImage: string | null; images: string[]; openingHours: string | null;
}

// Facility categories come from App Settings → Facility categories (useFacilityCategories).
const PALETTE = ['#e5544b', '#f5601e', '#e2a53b', '#22b365', '#2e8b57', '#3a86c8', '#1a73e8', '#6d5df6', '#8b6ff0', '#6b6460'];
const EMPTY = {
  type: 'RESTROOM', name: '', mapZone: '', color: '', lat: '54.6715', lng: '-1.6785',
  description: '', image: '', heroImage: '', images: [] as string[], openingHours: '',
};
type Form = typeof EMPTY & { id?: string };

const IMPORT_COLUMNS = [
  { key: 'name', label: 'Name', required: true },
  { key: 'type', label: 'Category' },
  { key: 'lat', label: 'Latitude', required: true },
  { key: 'lng', label: 'Longitude', required: true },
  { key: 'mapZone', label: 'Zone' },
  { key: 'description', label: 'Description' },
  { key: 'openingHours', label: 'Opening hours' },
  { key: 'color', label: 'Colour' },
];



export default function Facilities() {
  const [pois, setPois] = useState<Poi[]>([]);
  const [form, setForm] = useState<Form | null>(null);
  const [error, setError] = useState('');
  const [saving, setSaving] = useState(false);
  const [importOpen, setImportOpen] = useState(false);

  const load = useCallback(() => { api<Poi[]>('/admin/pois').then(setPois).catch(() => setError('Could not load facilities.')); }, []);
  useEffect(load, [load]);

  const cats = useFacilityCategories();
  // every pin that is not an attraction's or a restaurant's is a facility, whatever its category
  const facilities = pois.filter((p) => !PLACE_PIN_TYPES.some((t) => t.key === p.type));
  const tf = useTableFilter('facilities', facilities, {
    search: (p) => [p.name, cats.labelOf(p.type), p.mapZone, p.description],
    filters: [
      { key: 'type', label: 'All categories', options: cats.categories.map((c) => ({ value: c.key, label: c.label })), get: (p) => p.type },
      { key: 'zone', label: 'All zones', options: optionsFrom(facilities, (p) => p.mapZone), get: (p) => p.mapZone },
    ],
  });

  function openNew() { setForm({ ...EMPTY }); setError(''); }
  function openEdit(p: Poi) {
    setForm({
      id: p.id, type: p.type, name: p.name, mapZone: p.mapZone ?? '', color: p.color ?? '',
      lat: String(p.lat), lng: String(p.lng), description: p.description ?? '', image: p.image ?? '',
      heroImage: p.heroImage ?? '', images: p.images ?? [], openingHours: p.openingHours ?? '',
    });
    setError('');
  }

  async function save() {
    if (!form) return;
    if (!form.name.trim()) { setError('Name is required.'); return; }
    setSaving(true); setError('');
    const body = {
      type: form.type, name: form.name, mapZone: form.mapZone || null, color: form.color || null,
      lat: Number(form.lat), lng: Number(form.lng), description: form.description || null,
      image: form.image || null, heroImage: form.heroImage || null, images: form.images, openingHours: form.openingHours || null,
    };
    const t = uploadToast('Saving facility…');
    try {
      if (form.id) await apiUpload(`/admin/pois/${form.id}`, body, { method: 'PATCH', onProgress: (p) => t.progress(p) });
      else await apiUpload('/admin/pois', body, { method: 'POST', onProgress: (p) => t.progress(p) });
      t.success('Facility saved');
      setForm(null); load();
    } catch (e) { t.error(friendlyError(e, 'Save failed.')); setError('Save failed.'); }
    setSaving(false);
  }
  async function remove(p: Poi) {
    if (!(await confirmDelete(`Remove “${p.name}”?`))) return;
    await api(`/admin/pois/${p.id}`, { method: 'DELETE' }).catch(() => undefined);
    load();
  }

  async function importFacilities(rows: Record<string, string>[]) {
    const items = rows.map((row) => ({
      name: row.name,
      type: row.type || 'INFO', // the server files it under the category it names (key or name), else Information
      lat: row.lat, lng: row.lng,
      mapZone: row.mapZone || null,
      description: row.description || null,
      openingHours: row.openingHours || null,
      color: row.color || null,
    }));
    const res = await api<{ created: number; skipped: number }>('/admin/pois/bulk', { method: 'POST', body: JSON.stringify({ items }) });
    load();
    return res;
  }

  return (
    <div>
      <div className="page-actions">
        <div><h1>Facilities</h1><p className="subtitle" style={{ margin: 0 }}>Toilets, first aid, shops and any service shown on the app map under “Facilities”.</p></div>
        <div style={{ display: 'flex', gap: 10, flexWrap: 'wrap' }}>
          <Link href="/app-settings/map" className="tbtn" style={{ padding: '10px 14px' }}>Open map editor</Link>
          <button className="tbtn" onClick={() => setImportOpen(true)}>Import facilities (CSV)</button>
          <button className="primary" onClick={openNew}>+ Add facility</button>
        </div>
      </div>
      {error && !form && <div className="error">{error}</div>}

      <TableToolbar f={tf} placeholder="Search facilities…" noun="facilities" />
      <table className="dtable">
        <thead><tr><th>Name</th><th>Category</th><th>Zone</th><th>Colour</th><th>Location</th><th></th></tr></thead>
        <tbody>
          {facilities.length === 0 && <tr><td colSpan={6} style={{ color: 'var(--muted)' }}>No facilities yet.</td></tr>}
          {facilities.length > 0 && tf.rows.length === 0 && <NoMatches colSpan={6} onClear={tf.clear} />}
          {tf.rows.map((p) => (
            <tr key={p.id} {...rowLink(() => openEdit(p))}>
              <td><b>{p.name}</b></td>
              <td>{cats.emojiOf(p.type)} {cats.labelOf(p.type)}</td>
              <td>{p.mapZone ?? '—'}</td>
              <td><span style={{ display: 'inline-block', width: 16, height: 16, borderRadius: 4, background: p.color ?? cats.colorOf(p.type), verticalAlign: 'middle' }} /></td>
              <td style={{ fontVariantNumeric: 'tabular-nums', color: 'var(--muted)' }}>{p.lat.toFixed(4)}, {p.lng.toFixed(4)}</td>
              <td style={{ whiteSpace: 'nowrap', textAlign: 'right' }}>
                <button className="tbtn" onClick={() => openEdit(p)}>Edit</button>{' '}
                <QrButton type="poi" id={p.id} label={p.name} />{' '}
                <button className="tbtn danger" onClick={() => remove(p)}>Remove</button>
              </td>
            </tr>
          ))}
        </tbody>
      </table>

      {form && (
        <Drawer onClose={() => setForm(null)} width={560}>
            <h2>{form.id ? 'Edit facility' : 'Add facility'}</h2>
            <div className="form-grid">
              <div className="form-row full">
                <ImageField label="Marker image (optional)" value={form.image} onChange={(u) => setForm({ ...form, image: u })} width={64} height={64} maxDim={400} />
              </div>
              <div className="form-row"><label>Name *</label><input value={form.name} onChange={(e) => setForm({ ...form, name: e.target.value })} /></div>
              <div className="form-row"><label>Category</label>
                <select value={form.type} onChange={(e) => setForm({ ...form, type: e.target.value })}>
                  {cats.categories.map((c) => <option key={c.key} value={c.key}>{c.emoji} {c.label}{c.visible ? '' : ' (hidden)'}</option>)}
                  {!cats.isFacility(form.type) && <option value={form.type}>{cats.labelOf(form.type)}</option>}
                </select>
              </div>
              <div className="form-row"><label>Zone label</label><input value={form.mapZone} onChange={(e) => setForm({ ...form, mapZone: e.target.value })} /></div>
              <div className="form-row"><label>Opening hours</label><input placeholder="10:00–18:00" value={form.openingHours} onChange={(e) => setForm({ ...form, openingHours: e.target.value })} /></div>
              <div className="form-row"><label>Marker colour</label>
                <div className="swatches">
                  <button className={`swatch-btn ${!form.color ? 'on' : ''}`} style={{ background: cats.colorOf(form.type) }} onClick={() => setForm({ ...form, color: '' })} title="The category's colour" />
                  {PALETTE.map((c) => <button key={c} className={`swatch-btn ${form.color === c ? 'on' : ''}`} style={{ background: c }} onClick={() => setForm({ ...form, color: c })} />)}
                </div>
              </div>
              <div className="form-row"><label>Latitude</label><input value={form.lat} onChange={(e) => setForm({ ...form, lat: e.target.value })} /></div>
              <div className="form-row"><label>Longitude</label><input value={form.lng} onChange={(e) => setForm({ ...form, lng: e.target.value })} /></div>
              <div className="form-row full"><label>Description</label><textarea value={form.description} onChange={(e) => setForm({ ...form, description: e.target.value })} /></div>
              <div className="form-row full">
                <ImageField label="Detail page image (optional)" value={form.heroImage} onChange={(u) => setForm({ ...form, heroImage: u })} width={160} height={100} maxDim={1400} />
              </div>
              <div className="form-row full">
                <GalleryEditor images={form.images} onChange={(next) => setForm({ ...form, images: next })} />
              </div>
            </div>
            <p className="hint">Tip: use the map editor to place facilities visually.</p>
            {error && <div className="error">{error}</div>}
            <div className="modal-foot">
              <button className="btn-ghost" onClick={() => setForm(null)}>Cancel</button>
              <button className="primary" onClick={save} disabled={saving}>{saving ? 'Saving…' : form.id ? 'Save changes' : 'Create'}</button>
            </div>
          </Drawer>
      )}

      {importOpen && (
        <ImportCsvModal
          title="Import facilities"
          columns={IMPORT_COLUMNS}
          note={`type is a category's name or key, e.g. ${cats.categories.slice(0, 3).map((c) => `${c.label} or ${c.key}`).join(', ')} (anything not recognised is filed under Information). Manage categories under App Settings → Facility categories.`}
          onImport={importFacilities}
          onClose={() => setImportOpen(false)}
        />
      )}
    </div>
  );
}
