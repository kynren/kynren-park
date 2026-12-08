'use client';

import { useCallback, useEffect, useState } from 'react';
import { useParams } from 'next/navigation';
import { api, apiUpload, friendlyError } from '../../../../../lib/api';
import { confirmDelete } from '../../../../../lib/confirm';
import { uploadToast } from '../../../../../lib/toast';
import { QrButton } from '../../../../../components/QrButton';
import { GalleryEditor } from '../../../../../components/GalleryEditor';
import { ImportCsvModal } from '../../../../../components/ImportCsvModal';
import { ImageField } from '../../../../../components/ImageField';
import { VideoField } from '../../../../../components/VideoField';
import { SaveBar } from '../../../../../components/SaveBar';
import { SectionSelect } from '../../../../../components/SectionSelect';
import { SECTION_TYPE } from '../../../../../lib/sections';
import { Drawer } from '../../../../../components/Drawer';

const MENU_IMPORT_COLUMNS = [
  { key: 'name', label: 'Name', required: true },
  { key: 'description', label: 'Description' },
  { key: 'price', label: 'Price (£)' },
  { key: 'dietaryTags', label: 'Dietary tags' },
  { key: 'available', label: 'Available' },
];

interface Poi { id: string; name: string; type: string }
interface MenuItem { id: string; name: string; description: string | null; priceCents: number; image: string | null; dietaryTags: string[]; available: boolean }
interface Restaurant {
  id: string; name: string; slug: string; cuisine: string | null; description: string | null;
  priceRange: string; openingHours: string | null; heroImage: string | null; heroVideo?: string | null; images: string[]; clickCollect: boolean;
  active: boolean; poiId: string | null; insidePoiId?: string | null; menuItems: MenuItem[];
}

/** The part of a restaurant edited on this page (menu items save on their own), used to tell whether anything changed. */
const editable = (v: Restaurant) => JSON.stringify([v.name, v.cuisine, v.description, v.priceRange, v.openingHours, v.heroImage, v.heroVideo || null, v.images, v.clickCollect, v.active, v.poiId, v.insidePoiId ?? null]);

function pounds(cents: number) { return (cents / 100).toFixed(2); }

export default function RestaurantDetail() {
  const { id } = useParams<{ id: string }>();
  const [r, setR] = useState<Restaurant | null>(null);
  const [base, setBase] = useState('');
  const [pois, setPois] = useState<Poi[]>([]);
  const [error, setError] = useState('');
  const [saving, setSaving] = useState(false);
  const [saved, setSaved] = useState(false);
  const [item, setItem] = useState<(Partial<MenuItem> & { id?: string }) | null>(null);
  const [importOpen, setImportOpen] = useState(false);

  const load = useCallback(() => {
    api<Restaurant>(`/admin/restaurants/${id}`).then((v) => { setR(v); setBase(editable(v)); }).catch(() => setError('Could not load this restaurant.'));
    api<Poi[]>('/admin/pois').then(setPois).catch(() => undefined);
  }, [id]);
  useEffect(load, [load]);

  function set<K extends keyof Restaurant>(k: K, v: Restaurant[K]) { setR((cur) => (cur ? { ...cur, [k]: v } : cur)); }

  async function saveRestaurant() {
    if (!r) return;
    setSaving(true); setSaved(false); setError('');
    const t = uploadToast('Saving restaurant…');
    try {
      await apiUpload(`/admin/restaurants/${r.id}`, {
        name: r.name, cuisine: r.cuisine, description: r.description, priceRange: r.priceRange,
        openingHours: r.openingHours, heroImage: r.heroImage, heroVideo: r.heroVideo || null, images: r.images, clickCollect: r.clickCollect,
        active: r.active, poiId: r.poiId || null, insidePoiId: r.insidePoiId || null,
      }, { method: 'PATCH', onProgress: (p) => t.progress(p) });
      t.success('Restaurant saved');
      setBase(editable(r));
      setSaved(true); setTimeout(() => setSaved(false), 2500);
    } catch (e) { t.error(friendlyError(e, 'Save failed.')); setError('Save failed.'); }
    setSaving(false);
  }

  async function saveItem() {
    if (!item || !item.name?.trim() || !r) { setError('Item name is required.'); return; }
    const body = {
      name: item.name, description: item.description ?? null, image: item.image ?? null,
      priceCents: item.priceCents ?? 0, dietaryTags: item.dietaryTags ?? [], available: item.available ?? true,
    };
    const t = uploadToast('Saving item…');
    try {
      if (item.id) await apiUpload(`/admin/menu-items/${item.id}`, body, { method: 'PATCH', onProgress: (p) => t.progress(p) });
      else await apiUpload(`/admin/restaurants/${r.id}/menu-items`, body, { method: 'POST', onProgress: (p) => t.progress(p) });
      t.success('Item saved');
      setItem(null); load();
    } catch (e) { t.error(friendlyError(e, 'Could not save the item.')); setError('Could not save the item.'); }
  }

  async function removeItem(mi: MenuItem) {
    if (!(await confirmDelete(`Remove “${mi.name}” from the menu?`))) return;
    await api(`/admin/menu-items/${mi.id}`, { method: 'DELETE' }).catch(() => undefined);
    load();
  }

  async function importMenu(rows: Record<string, string>[]) {
    const items = rows.map((row) => ({
      name: row.name,
      description: row.description || null,
      priceCents: Math.round(parseFloat(row.price || '0') * 100) || 0,
      dietaryTags: row.dietaryTags ? row.dietaryTags.split(';').map((t) => t.trim()).filter(Boolean) : [],
      available: row.available ? !/^(false|no|0)$/i.test(row.available.trim()) : true,
    }));
    const res = await api<{ created: number; skipped: number }>(`/admin/restaurants/${id}/menu-items/bulk`, {
      method: 'POST', body: JSON.stringify({ items }),
    });
    load();
    return res;
  }

  if (!r) return <div>{error ? <div className="error">{error}</div> : <p style={{ color: 'var(--muted)' }}>Loading…</p>}</div>;

  return (
    <div>
      <div className="page-actions">
        <div>
          <h1>{r.name}</h1>
          <p className="subtitle" style={{ margin: 0 }}>Featured image, details and menu.{' '}
            <span className={`pillbadge ${r.active ? 'on' : 'off'}`}>{r.active ? 'Visible in app' : 'Hidden'}</span></p>
        </div>
        <QrButton type="restaurant" id={r.id} label={r.name} />
      </div>
      {error && <div className="error">{error}</div>}

      <div className="card" style={{ padding: 16, marginBottom: 20 }}>
        <div className="form-grid">
          <div className="form-row full">
            <ImageField label="Featured image" value={r.heroImage} onChange={(u) => set('heroImage', u)} onError={setError}
              hint="Shows on the map pin, food list and detail screen." />
          </div>
          <div className="form-row full">
            <VideoField label="Header video (optional)" value={r.heroVideo} onChange={(u) => set('heroVideo', u)} onError={setError}
              hint="A short MP4 that plays silently at the top of this page in the app. The featured image shows while it loads." />
          </div>
          <div className="form-row full">
            <GalleryEditor images={r.images ?? []} onChange={(next) => set('images', next)} />
          </div>
          <div className="form-row"><label>Name *</label><input value={r.name} onChange={(e) => set('name', e.target.value)} /></div>
          <div className="form-row"><label>Cuisine</label><input value={r.cuisine ?? ''} onChange={(e) => set('cuisine', e.target.value)} /></div>
          <div className="form-row"><label>Price range</label>
            <select value={r.priceRange} onChange={(e) => set('priceRange', e.target.value)}>
              <option value="BUDGET">£ Budget</option><option value="MODERATE">££ Moderate</option><option value="PREMIUM">£££ Premium</option>
            </select>
          </div>
          <div className="form-row"><label>Serving times</label><input placeholder="10:00–19:30" value={r.openingHours ?? ''} onChange={(e) => set('openingHours', e.target.value)} /></div>
          <div className="form-row full"><label>Description</label><textarea value={r.description ?? ''} onChange={(e) => set('description', e.target.value)} /></div>
          <div className="form-row"><label>Map location (POI)</label>
            <select value={r.poiId ?? ''} disabled={!!r.insidePoiId} onChange={(e) => set('poiId', e.target.value)}>
              <option value="">— none —</option>
              {pois.filter((p) => p.type === 'RESTAURANT' || !p.type).map((p) => <option key={p.id} value={p.id}>{p.name}</option>)}
            </select>
          </div>
          <SectionSelect pins={pois} value={r.insidePoiId ?? ''} hasOwnPin={!!r.poiId} onChange={(v) => set('insidePoiId', v || null)} />
          <div className="form-row"><label className="checkline"><input type="checkbox" checked={r.clickCollect} onChange={(e) => set('clickCollect', e.target.checked)} /> Click &amp; Collect</label></div>
          <div className="form-row"><label className="checkline"><input type="checkbox" checked={r.active} onChange={(e) => set('active', e.target.checked)} /> Visible in app</label></div>
        </div>
      </div>

      <div className="page-actions">
        <div><h2 style={{ margin: 0 }}>Menu <span style={{ color: 'var(--muted)', fontWeight: 600 }}>({r.menuItems.length})</span></h2><p className="subtitle" style={{ margin: 0 }}>Each item can have an image and a price.</p></div>
        <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
          <button className="tbtn" onClick={() => setImportOpen(true)}>Import menu (CSV)</button>
          <button className="primary" onClick={() => { setItem({ available: true, priceCents: 0, dietaryTags: [] }); setError(''); }}>+ Add item</button>
        </div>
      </div>

      {r.menuItems.length === 0 && <div className="card" style={{ textAlign: 'center', color: 'var(--muted)' }}>No menu items yet. Add one, or import your menu from a spreadsheet.</div>}
      <div className="itemgrid">
        {r.menuItems.map((mi) => (
          <div key={mi.id} className={`itemcard ${mi.available ? '' : 'off'}`}>
            <div className="mediabox">{mi.image && <img src={mi.image} alt="" />}</div>
            <div className="itemcard-body">
              <div className="itemcard-top">
                <b>{mi.name}</b>
                <span className="itemcard-price">£{pounds(mi.priceCents)}</span>
              </div>
              {mi.description && <p className="hint" style={{ margin: '2px 0' }}>{mi.description}</p>}
              {mi.dietaryTags && mi.dietaryTags.length > 0 && <p className="hint" style={{ margin: '2px 0' }}>{mi.dietaryTags.join(' · ')}</p>}
              {!mi.available && <span className="pillbadge off">Unavailable</span>}
              <div className="itemcard-actions">
                <button className="tbtn" onClick={() => setItem({ ...mi })}>Edit</button>
                <QrButton type="menu-item" id={mi.id} label={mi.name} parentSlug={r.slug} />
                <button className="tbtn danger" onClick={() => removeItem(mi)}>Remove</button>
              </div>
            </div>
          </div>
        ))}
      </div>

      <SaveBar dirty={editable(r) !== base} saving={saving} saved={saved} onSave={saveRestaurant} onDiscard={load} />

      {item && (
        <Drawer onClose={() => setItem(null)} width={480}>
            <h2>{item.id ? 'Edit item' : 'Add item'}</h2>
            <div className="form-grid">
              <div className="form-row full">
                <ImageField label="Item image" value={item.image} onChange={(u) => setItem({ ...item, image: u })} onError={setError} width={96} height={96} maxDim={900} />
              </div>
              <div className="form-row full"><label>Name *</label><input value={item.name ?? ''} onChange={(e) => setItem({ ...item, name: e.target.value })} /></div>
              <div className="form-row"><label>Price (£)</label><input type="number" step="0.01" min="0" value={((item.priceCents ?? 0) / 100).toString()} onChange={(e) => setItem({ ...item, priceCents: Math.round(parseFloat(e.target.value || '0') * 100) })} /></div>
              <div className="form-row"><label className="checkline"><input type="checkbox" checked={item.available ?? true} onChange={(e) => setItem({ ...item, available: e.target.checked })} /> Available</label></div>
              <div className="form-row full"><label>Description</label><textarea value={item.description ?? ''} onChange={(e) => setItem({ ...item, description: e.target.value })} /></div>
            </div>
            {error && <div className="error">{error}</div>}
            <div className="modal-foot">
              <button className="btn-ghost" onClick={() => setItem(null)}>Cancel</button>
              <button className="primary" onClick={saveItem}>{item.id ? 'Save item' : 'Add item'}</button>
            </div>
          </Drawer>
      )}

      {importOpen && (
        <ImportCsvModal
          title="Import menu"
          columns={MENU_IMPORT_COLUMNS}
          note="dietaryTags is optional and semicolon-separated, e.g. vegan;gf. available defaults to yes unless set to false/no/0."
          onImport={importMenu}
          onClose={() => setImportOpen(false)}
        />
      )}
    </div>
  );
}
