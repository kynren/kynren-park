'use client';

import { useCallback, useEffect, useState } from 'react';
import { QRCodeSVG } from 'qrcode.react';
import { api, friendlyError } from '../../../../lib/api';
import { confirmDelete, confirmAction } from '../../../../lib/confirm';
import { toastError, toastSuccess } from '../../../../lib/toast';
import { Drawer } from '../../../../components/Drawer';
import { rowLink } from '../../../../lib/rowlink';

interface Settings { helpPhone: string; helpText: string; passportEnabled: boolean; passportTitle: string; passportReward: string }
interface Stamp { id: string; code: string; link: string; name: string; clue: string | null; emoji: string; poiId: string | null; sortOrder: number; active: boolean }
interface Poi { id: string; name: string; type: string }
type StampForm = { id?: string; name: string; clue: string; emoji: string; poiId: string; active: boolean; code?: string; link?: string };

const STAMP_EMOJI = ['⭐', '🛡️', '⚔️', '🏰', '🐉', '🦅', '🐎', '👑', '🗝️', '📜', '🌳', '🔥', '🪓', '🎭', '🌊', '🍀'];

export default function GuestExperiencePage() {
  const [settings, setSettings] = useState<Settings | null>(null);
  const [stamps, setStamps] = useState<Stamp[]>([]);
  const [pois, setPois] = useState<Poi[]>([]);
  const [wallet, setWallet] = useState<{ apple: boolean; google: boolean } | null>(null);
  const [form, setForm] = useState<StampForm | null>(null);
  const [poster, setPoster] = useState<Stamp | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');

  const load = useCallback(async () => {
    try {
      const [s, st] = await Promise.all([api<Settings>('/admin/guest/settings'), api<Stamp[]>('/admin/guest/stamps')]);
      setSettings(s); setStamps(st); setError('');
    } catch (e) { setError(friendlyError(e, 'Could not load the guest settings.')); }
    api<Poi[]>('/admin/pois').then(setPois).catch(() => setPois([]));
    api<{ apple: boolean; google: boolean }>('/wallet/status').then(setWallet).catch(() => setWallet(null));
  }, []);
  useEffect(() => { load(); }, [load]);

  async function saveSettings(patch: Partial<Settings>) {
    if (!settings) return;
    setBusy(true);
    try {
      setSettings(await api<Settings>('/admin/guest/settings', { method: 'PUT', body: JSON.stringify(patch) }));
      toastSuccess('Saved. Guests see it on their next refresh.');
    } catch (e) { toastError(friendlyError(e, 'Could not save.')); }
    finally { setBusy(false); }
  }

  async function saveStamp() {
    if (!form) return;
    if (!form.name.trim()) { setError('Give the stamp a name.'); return; }
    setBusy(true); setError('');
    const body = JSON.stringify({ name: form.name.trim(), clue: form.clue, emoji: form.emoji, poiId: form.poiId || null, active: form.active, sortOrder: form.id ? undefined : stamps.length });
    try {
      if (form.id) await api(`/admin/guest/stamps/${form.id}`, { method: 'PATCH', body });
      else await api('/admin/guest/stamps', { method: 'POST', body });
      setForm(null); load();
    } catch (e) { setError(friendlyError(e, 'Could not save the stamp.')); }
    finally { setBusy(false); }
  }

  async function removeStamp() {
    if (!form?.id || !(await confirmDelete(`Delete the stamp “${form.name}”? Its poster stops working. Guests who already have it keep it.`))) return;
    await api(`/admin/guest/stamps/${form.id}`, { method: 'DELETE' }).catch(() => undefined);
    setForm(null); load();
  }

  async function newCode() {
    if (!form?.id || !(await confirmAction('The poster that is up now stops working, and you will need to print and put up the new one. Use this if a poster was copied or shared online.', 'Give this stamp a new code?', 'New code'))) return;
    const r = await api<Stamp>(`/admin/guest/stamps/${form.id}/new-code`, { method: 'POST' });
    setForm({ ...form, code: r.code, link: r.link }); load();
    toastSuccess('New code made. Print the new poster.');
  }

  const placeName = (id: string | null) => pois.find((p) => p.id === id)?.name ?? null;

  if (!settings) return <div>{error ? <div className="error">{error}</div> : <p className="hint">Loading…</p>}</div>;

  return (
    <div>
      <div className="page-actions" style={{ marginTop: 0 }}>
        <div>
          <h1>Guest experience</h1>
          <p className="subtitle" style={{ margin: 0 }}>The “Need help?” screen, the Storied Lands passport (a stamp trail for families) and tickets in phone wallets.</p>
        </div>
      </div>
      {error && !form && <div className="error">{error}</div>}

      <div className="panel" style={{ marginBottom: 16 }}>
        <div className="panel-head"><span className="panel-title">Need help?</span></div>
        <p className="hint" style={{ marginTop: 0 }}>Guests open this from Home. It shows the nearest information and first aid points, where they are in the park (to show staff), and this number to call.</p>
        <HelpForm settings={settings} busy={busy} onSave={saveSettings} />
      </div>

      <div className="panel" style={{ marginBottom: 16 }}>
        <div className="panel-head">
          <span className="panel-title">Storied Lands passport</span>
          <label className="checkline"><input type="checkbox" checked={settings.passportEnabled} disabled={busy} onChange={(e) => saveSettings({ passportEnabled: e.target.checked })} /> Shown in the app</label>
        </div>
        <p className="hint" style={{ marginTop: 0 }}>
          Put up a poster for each stamp around the park. Guests scan it with the app to collect the stamp; collecting them all earns the reward below. Progress stays on the guest&apos;s phone: no account needed.
        </p>
        <PassportForm settings={settings} busy={busy} onSave={saveSettings} />

        <div className="page-actions" style={{ margin: '14px 0 8px' }}>
          <b>Stamps ({stamps.filter((s) => s.active).length} in use)</b>
          <button className="primary" onClick={() => { setForm({ name: '', clue: '', emoji: '⭐', poiId: '', active: true }); setError(''); }}>+ Add stamp</button>
        </div>
        <table className="dtable">
          <thead><tr><th style={{ width: 48 }}></th><th>Stamp</th><th>Where</th><th>In the app</th><th></th></tr></thead>
          <tbody>
            {stamps.length === 0 && <tr><td colSpan={5} style={{ color: 'var(--muted)' }}>No stamps yet. Add one for each poster you will put up (five to ten works well).</td></tr>}
            {stamps.map((s) => (
              <tr key={s.id} {...rowLink(() => { setForm({ id: s.id, name: s.name, clue: s.clue ?? '', emoji: s.emoji, poiId: s.poiId ?? '', active: s.active, code: s.code, link: s.link }); setError(''); }, s.active ? '' : 'rowdim')}>
                <td style={{ fontSize: 22 }}>{s.emoji}</td>
                <td><b>{s.name}</b>{s.clue && <div style={{ color: 'var(--muted)', fontSize: 12 }}>{s.clue}</div>}</td>
                <td>{placeName(s.poiId) ?? <span style={{ color: 'var(--muted)' }}>—</span>}</td>
                <td>{s.active ? <span className="tag-on">In use</span> : <span className="tag-off">Off</span>}</td>
                <td style={{ textAlign: 'right' }}><button className="tbtn" onClick={(e) => { e.stopPropagation(); setPoster(s); }}>Poster</button></td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>

      <div className="panel">
        <div className="panel-head"><span className="panel-title">Tickets in phone wallets</span></div>
        {wallet && (wallet.apple || wallet.google) ? (
          <div className="alert ok" style={{ marginBottom: 0 }}>
            Guests can add their tickets to {[wallet.apple && 'Apple Wallet', wallet.google && 'Google Wallet'].filter(Boolean).join(' and ')}.
            {!(wallet.apple && wallet.google) && ` ${wallet.apple ? 'Google Wallet' : 'Apple Wallet'} is not set up yet.`}
          </div>
        ) : (
          <p className="hint" style={{ margin: 0 }}>
            Not set up yet, so the app does not offer it. It needs the park&apos;s own Apple “Pass Type ID” certificate and a Google Wallet issuer account, added to the server: see docs/WALLET.md.
          </p>
        )}
      </div>

      {form && (
        <Drawer onClose={() => setForm(null)} width={520} label={form.id ? 'Edit stamp' : 'Add a stamp'}>
          <h2>{form.id ? 'Edit stamp' : 'Add a stamp'}</h2>
          <div className="form-grid">
            <div className="form-row full"><label>Name *</label><input autoFocus value={form.name} maxLength={60} placeholder="e.g. The Viking longship" onChange={(e) => setForm({ ...form, name: e.target.value })} /></div>
            <div className="form-row full"><label>Clue (optional)</label><input value={form.clue} maxLength={200} placeholder="e.g. Find the ship that sailed up the Wear" onChange={(e) => setForm({ ...form, clue: e.target.value })} />
              <span className="hint">Shown for stamps not found yet, to help children look.</span></div>
            <div className="form-row full"><label>Symbol</label>
              <div className="symbolgrid">
                {STAMP_EMOJI.map((x) => <button key={x} type="button" className={`symbolbtn ${form.emoji === x ? 'on' : ''}`} onClick={() => setForm({ ...form, emoji: x })} aria-label={`Use ${x}`}>{x}</button>)}
              </div>
            </div>
            <div className="form-row full"><label>Where it is (optional)</label>
              <select value={form.poiId} onChange={(e) => setForm({ ...form, poiId: e.target.value })}>
                <option value="">Not on the map</option>
                {pois.map((p) => <option key={p.id} value={p.id}>{p.name}</option>)}
              </select>
              <span className="hint">Once found, the stamp shows where it was on the guest&apos;s map.</span></div>
            <div className="form-row full"><label className="checkline"><input type="checkbox" checked={form.active} onChange={(e) => setForm({ ...form, active: e.target.checked })} /> In use (part of the passport)</label></div>
          </div>
          {form.id && (
            <div className="fsec">
              <span className="fsec-title">Poster code</span>
              <p className="hint" style={{ marginTop: 0 }}>If a poster was copied or shared online, give the stamp a new code and put up the new poster.</p>
              <button type="button" className="tbtn" onClick={newCode}>New code</button>{' '}
              <button type="button" className="tbtn danger" onClick={removeStamp}>Delete stamp</button>
            </div>
          )}
          {error && <div className="error">{error}</div>}
          <div className="modal-foot">
            <button className="btn-ghost" onClick={() => setForm(null)}>Cancel</button>
            <button className="primary" onClick={saveStamp} disabled={busy}>{busy ? 'Saving…' : form.id ? 'Save changes' : 'Add stamp'}</button>
          </div>
        </Drawer>
      )}

      {poster && (
        <Drawer onClose={() => setPoster(null)} width={560} label="Poster">
          <h2>Poster for “{poster.name}”</h2>
          <p className="hint" style={{ marginTop: 0 }}>Print it and put it up where the stamp is. Guests scan it with the app&apos;s scanner (Home → Scan).</p>
          <div className="stampposter">
            <div className="sp-emoji">{poster.emoji}</div>
            <div className="sp-title">{settings.passportTitle}</div>
            <div className="sp-name">{poster.name}</div>
            <QRCodeSVG value={poster.link} size={260} marginSize={2} level="M" />
            <div className="sp-how">Open the Kynren app, tap Scan, and point it here to collect this stamp.</div>
          </div>
          <div className="modal-foot">
            <button className="btn-ghost" onClick={() => setPoster(null)}>Close</button>
            <button className="primary" onClick={() => window.print()}>Print</button>
          </div>
        </Drawer>
      )}
    </div>
  );
}

function HelpForm({ settings, busy, onSave }: { settings: Settings; busy: boolean; onSave: (p: Partial<Settings>) => void }) {
  const [phone, setPhone] = useState(settings.helpPhone);
  const [text, setText] = useState(settings.helpText);
  const dirty = phone !== settings.helpPhone || text !== settings.helpText;
  return (
    <div className="form-grid">
      <div className="form-row"><label>Number guests can call</label><input value={phone} maxLength={30} placeholder="e.g. 01388 123456" onChange={(e) => setPhone(e.target.value)} /></div>
      <div className="form-row"><label>A line under it (optional)</label><input value={text} maxLength={240} placeholder="e.g. Staff in red jackets can help anywhere in the park" onChange={(e) => setText(e.target.value)} /></div>
      <div className="form-row full"><div><button className="primary" disabled={!dirty || busy} onClick={() => onSave({ helpPhone: phone, helpText: text })}>Save</button></div></div>
    </div>
  );
}

function PassportForm({ settings, busy, onSave }: { settings: Settings; busy: boolean; onSave: (p: Partial<Settings>) => void }) {
  const [title, setTitle] = useState(settings.passportTitle);
  const [reward, setReward] = useState(settings.passportReward);
  const dirty = title !== settings.passportTitle || reward !== settings.passportReward;
  return (
    <div className="form-grid">
      <div className="form-row"><label>Name</label><input value={title} maxLength={60} onChange={(e) => setTitle(e.target.value)} /></div>
      <div className="form-row"><label>Reward for collecting them all</label><input value={reward} maxLength={300} placeholder="e.g. A free badge: show the completed passport at the Gift Shop" onChange={(e) => setReward(e.target.value)} /></div>
      <div className="form-row full"><div><button className="primary" disabled={!dirty || busy} onClick={() => onSave({ passportTitle: title, passportReward: reward })}>Save</button></div></div>
    </div>
  );
}
