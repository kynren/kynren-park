'use client';

import { useState } from 'react';
import Link from 'next/link';
import { api, friendlyError } from '../../../../lib/api';
import { confirmDelete } from '../../../../lib/confirm';
import { useFacilityCategories, type FacilityCategory } from '../../../../lib/facilityCategories';
import { Drawer } from '../../../../components/Drawer';
import { rowLink } from '../../../../lib/rowlink';
import { useTableFilter } from '../../../../lib/tableFilter';
import { TableToolbar, NoMatches } from '../../../../components/TableToolbar';

const SWATCHES = ['#3a86c8', '#1b2b4b', '#db0833', '#e5544b', '#f5601e', '#e2a53b', '#22b365', '#2e8b57', '#6d5df6', '#8b6ff0', '#d6336c', '#6b6460'];
const SYMBOLS = ['🚻', '⛑️', '🛍️', '🅿️', '♿', '🍼', '🧺', '🚪', 'ℹ️', '🚰', '🔌', '🏧', '🔒', '🎟️', '🐾', '🚌', '🍦', '☕', '🎁', '📷', '🚭', '🧯', '👶', '📍'];

type Form = { key?: string; label: string; emoji: string; color: string; visible: boolean; builtIn: boolean; inUse: number };
const EMPTY: Form = { label: '', emoji: '📍', color: '#3a86c8', visible: true, builtIn: false, inUse: 0 };

export default function FacilityCategoriesPage() {
  const { categories, reload, error: loadError } = useFacilityCategories();
  const [form, setForm] = useState<Form | null>(null);
  const [moveTo, setMoveTo] = useState('');
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);

  const tf = useTableFilter('facility-categories', categories, {
    search: (c) => [c.label, c.key],
    filters: [
      { key: 'shown', label: 'Shown or hidden', options: [{ value: 'yes', label: 'Shown in the app' }, { value: 'no', label: 'Hidden' }], get: (c) => (c.visible ? 'yes' : 'no') },
      { key: 'kind', label: 'Built-in or added', options: [{ value: 'built', label: 'Built in' }, { value: 'added', label: 'Added by staff' }], get: (c) => (c.builtIn ? 'built' : 'added') },
    ],
  });

  function openNew() { setForm({ ...EMPTY }); setMoveTo(''); setError(''); }
  function openEdit(c: FacilityCategory) {
    setForm({ key: c.key, label: c.label, emoji: c.emoji, color: c.color, visible: c.visible, builtIn: c.builtIn, inUse: c.inUse ?? 0 });
    setMoveTo(''); setError('');
  }

  async function save() {
    if (!form) return;
    if (!form.label.trim()) { setError('Give the category a name.'); return; }
    setBusy(true); setError('');
    try {
      const body = JSON.stringify({ label: form.label.trim(), emoji: form.emoji, color: form.color, visible: form.visible });
      if (form.key) await api(`/admin/facility-categories/${form.key}`, { method: 'PATCH', body });
      else await api('/admin/facility-categories', { method: 'POST', body });
      setForm(null); reload();
    } catch (e) { setError(friendlyError(e, 'Could not save the category.')); }
    finally { setBusy(false); }
  }

  async function remove() {
    if (!form?.key) return;
    if (form.inUse > 0 && !moveTo) { setError(`Choose where the ${form.inUse} facilit${form.inUse === 1 ? 'y' : 'ies'} in this category should go.`); return; }
    const target = categories.find((c) => c.key === moveTo)?.label;
    const msg = form.inUse > 0
      ? `Delete “${form.label}” and move its ${form.inUse} facilit${form.inUse === 1 ? 'y' : 'ies'} to “${target}”?`
      : `Delete “${form.label}”?`;
    if (!(await confirmDelete(msg))) return;
    setBusy(true); setError('');
    try {
      await api(`/admin/facility-categories/${form.key}${form.inUse > 0 ? `?moveTo=${encodeURIComponent(moveTo)}` : ''}`, { method: 'DELETE' });
      setForm(null); reload();
    } catch (e) { setError(friendlyError(e, 'Could not delete the category.')); }
    finally { setBusy(false); }
  }

  async function move(key: string, dir: -1 | 1) {
    const keys = categories.map((c) => c.key);
    const i = keys.indexOf(key), j = i + dir;
    if (i < 0 || j < 0 || j >= keys.length) return;
    [keys[i], keys[j]] = [keys[j], keys[i]];
    try { await api('/admin/facility-categories/order', { method: 'POST', body: JSON.stringify({ keys }) }); reload(); }
    catch (e) { setError(friendlyError(e, 'Could not change the order.')); }
  }

  const reordering = !tf.active; // moving rows up and down only makes sense on the whole list

  return (
    <div>
      <div className="page-actions">
        <div>
          <h1>Facility categories</h1>
          <p className="subtitle" style={{ margin: 0 }}>The kinds of facility on the map: their name, symbol and colour in the app, the order of the filters, and which are shown. Add any the park needs.</p>
        </div>
        <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
          <Link href="/app-settings/facilities" className="tbtn" style={{ padding: '10px 14px' }}>Facilities</Link>
          <button className="primary" onClick={openNew}>+ Add category</button>
        </div>
      </div>
      {loadError && <div className="alert warn">{loadError}</div>}
      {error && !form && <div className="error">{error}</div>}

      <TableToolbar f={tf} placeholder="Search categories…" noun="categories" />
      <table className="dtable">
        <thead><tr><th style={{ width: 56 }}></th><th>Category</th><th>Facilities</th><th>In the app</th><th style={{ width: 92 }}>Order</th><th></th></tr></thead>
        <tbody>
          {categories.length > 0 && tf.rows.length === 0 && <NoMatches colSpan={6} onClear={tf.clear} />}
          {tf.rows.map((c) => {
            const idx = categories.findIndex((x) => x.key === c.key);
            return (
              <tr key={c.key} {...rowLink(() => openEdit(c), c.visible ? '' : 'rowdim')}>
                <td><span className="catbadge" style={{ background: c.color }}>{c.emoji}</span></td>
                <td>
                  <b>{c.label}</b> {c.builtIn && <span className="pillbadge off" title="Used by name in the app, so it can be renamed or hidden but not deleted">Built in</span>}
                  <div style={{ color: 'var(--muted)', fontSize: 11.5 }}>{c.key}</div>
                </td>
                <td>{c.inUse ?? 0}</td>
                <td>{c.visible ? <span className="tag-on">Shown</span> : <span className="tag-off">Hidden</span>}</td>
                <td style={{ whiteSpace: 'nowrap' }}>
                  <button className="tbtn" disabled={!reordering || idx === 0} onClick={() => move(c.key, -1)} aria-label={`Move ${c.label} up`} title={reordering ? 'Move up' : 'Clear the search to reorder'}>▲</button>{' '}
                  <button className="tbtn" disabled={!reordering || idx === categories.length - 1} onClick={() => move(c.key, 1)} aria-label={`Move ${c.label} down`} title={reordering ? 'Move down' : 'Clear the search to reorder'}>▼</button>
                </td>
                <td style={{ textAlign: 'right' }}><button className="tbtn" onClick={() => openEdit(c)}>Edit</button></td>
              </tr>
            );
          })}
        </tbody>
      </table>
      <p className="hint">The order here is the order of the facility filters on the app map. Hidden categories, and their facilities, do not appear in the app.</p>

      {form && (
        <Drawer onClose={() => setForm(null)} width={520}>
          <h2>{form.key ? 'Edit category' : 'Add a category'}</h2>
          <div className="form-grid">
            <div className="form-row full"><label>Name *</label><input autoFocus value={form.label} maxLength={40} placeholder="e.g. Water refill" onChange={(e) => setForm({ ...form, label: e.target.value })} /></div>

            <div className="form-row full"><label>Symbol</label>
              <div style={{ display: 'flex', gap: 10, alignItems: 'center' }}>
                <input value={form.emoji} maxLength={4} style={{ width: 70, fontSize: 20, textAlign: 'center' }} onChange={(e) => setForm({ ...form, emoji: e.target.value })} aria-label="Symbol" />
                <span className="hint" style={{ margin: 0 }}>Type or paste any emoji, or pick one:</span>
              </div>
              <div className="symbolgrid">
                {SYMBOLS.map((s) => <button key={s} type="button" className={`symbolbtn ${form.emoji === s ? 'on' : ''}`} onClick={() => setForm({ ...form, emoji: s })} aria-label={`Use ${s}`}>{s}</button>)}
              </div>
            </div>

            <div className="form-row full"><label>Colour</label>
              <div className="swatches">
                {SWATCHES.map((c) => <button key={c} type="button" className={`swatch-btn ${form.color === c ? 'on' : ''}`} style={{ background: c }} onClick={() => setForm({ ...form, color: c })} aria-label={`Colour ${c}`} />)}
                <input type="color" value={form.color} onChange={(e) => setForm({ ...form, color: e.target.value })} aria-label="Any colour" style={{ width: 40, height: 28, padding: 2 }} />
              </div>
            </div>

            <div className="form-row full">
              <label className="checkline"><input type="checkbox" checked={form.visible} onChange={(e) => setForm({ ...form, visible: e.target.checked })} /> Show in the app</label>
              <span className="hint">When hidden, this category and its facilities are not on the app map.</span>
            </div>

            <div className="form-row full"><label>How it looks in the app</label>
              <div style={{ display: 'flex', alignItems: 'center', gap: 14 }}>
                <span className="catpin" style={{ background: form.color }}>{form.emoji}</span>
                <span className="catchip">{form.emoji} {form.label || 'Name'}</span>
              </div>
            </div>
          </div>

          {form.key && !form.builtIn && (
            <div className="fsec">
              <span className="fsec-title">Delete this category</span>
              {form.inUse > 0 ? (
                <div className="form-row"><label>{form.inUse} facilit{form.inUse === 1 ? 'y uses' : 'ies use'} it. Move {form.inUse === 1 ? 'it' : 'them'} to</label>
                  <select value={moveTo} onChange={(e) => setMoveTo(e.target.value)}>
                    <option value="">Choose a category…</option>
                    {categories.filter((c) => c.key !== form.key).map((c) => <option key={c.key} value={c.key}>{c.emoji} {c.label}</option>)}
                  </select>
                </div>
              ) : <p className="hint" style={{ marginTop: 0 }}>No facilities use it.</p>}
              <button type="button" className="tbtn danger" onClick={remove} disabled={busy}>Delete category</button>
            </div>
          )}
          {form.builtIn && <p className="hint">This category is built in: the app looks it up by name (for example the nearest toilets, or the entrance on a ticket). You can rename, recolour or hide it, but not delete it.</p>}

          {error && <div className="error">{error}</div>}
          <div className="modal-foot">
            <button className="btn-ghost" onClick={() => setForm(null)}>Cancel</button>
            <button className="primary" onClick={save} disabled={busy}>{busy ? 'Saving…' : form.key ? 'Save changes' : 'Add category'}</button>
          </div>
        </Drawer>
      )}
    </div>
  );
}
