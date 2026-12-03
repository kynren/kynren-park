'use client';

import { SECTION_TYPE, insideOf } from '../../../../lib/sections';
import { useCallback, useEffect, useMemo, useRef, useState, type CSSProperties } from 'react';
import { api, apiUpload, friendlyError } from '../../../../lib/api';
import { confirmDelete, promptText } from '../../../../lib/confirm';
import { uploadToast } from '../../../../lib/toast';
import { findWalkways, walkGridPreview } from '../../../../lib/find-walkways';
import { fitGeoCalibration, type GeoCalibration, type GeoPoint, type WalkGrid } from '@kynren/shared';
import { QrButton } from '../../../../components/QrButton';
import { GalleryEditor } from '../../../../components/GalleryEditor';
import { Drawer } from '../../../../components/Drawer';
import { useFacilityCategories, PLACE_PIN_TYPES } from '../../../../lib/facilityCategories';

interface Poi { id: string; type: string; name: string; lat: number; lng: number; color: string | null; mapZone: string | null; image: string | null; description?: string | null; heroImage?: string | null; images?: string[]; openingHours?: string | null }
interface MapConfig { markerColor: string; markerStyle: string; mapImageUrl: string | null; initialZoom?: number; maxZoom?: number; centerLat?: number | null; centerLng?: number | null; popupAnimation?: string }
interface ParkMap { id: string; name: string; imageUrl: string | null; bgColor: string | null; isDefault: boolean; walkGrid?: WalkGrid | null; geoCalibration?: GeoCalibration | null }
// A landmark being marked: where it is on the picture (fractions) and its real coordinates as typed or pasted ("54.67349, -1.68041").
interface Landmark { key: string; u: number; v: number; label: string; coords: string }
// Reads "lat, lng" the way Google Maps copies it. Null when it is not two numbers that could be a position.
function readCoords(text: string): { lat: number; lng: number } | null {
  const n = text.match(/-?\d+(?:\.\d+)?/g);
  if (!n || n.length !== 2) return null;
  const lat = Number(n[0]), lng = Number(n[1]);
  return Math.abs(lat) <= 90 && Math.abs(lng) <= 180 ? { lat, lng } : null;
}
interface EntityLite { id: string; name: string; poiId: string | null; insidePoiId?: string | null; heroImage?: string | null; category?: string }
type DragEntity = { kind: 'attraction' | 'restaurant' | 'shop' | 'facility'; id?: string; type?: string; name: string; heroImage?: string | null };

// The facility kinds offered in the drag palette come from App Settings → Facility categories.
const dragChipStyle: CSSProperties = { display: 'inline-flex', alignItems: 'center', gap: 4, padding: '6px 10px', borderRadius: 999, background: 'var(--card)', border: '1px solid var(--border)', color: 'var(--ink)', fontSize: 12, fontWeight: 600, cursor: 'grab' };
// Fixed projection bounds for the park, so pins never reproject when one is added/moved.
const PARK_BOUNDS = { minLat: 54.668, maxLat: 54.675, minLng: -1.684, maxLng: -1.674 };
const CANVAS_ASPECT = 7 / 5; // the .mapcanvas aspect-ratio; the base map is contain-fitted inside it

const PALETTE = ['#e5544b', '#f5601e', '#e2a53b', '#22b365', '#2e8b57', '#3a86c8', '#1a73e8', '#6d5df6', '#8b6ff0', '#6b6460'];

export default function MapEditor() {
  const cats = useFacilityCategories();
  const colorOf = (p: Poi) => p.color || cats.colorOf(p.type);
  const [pois, setPois] = useState<Poi[]>([]);
  const [config, setConfig] = useState<MapConfig>({ markerColor: '#1a73e8', markerStyle: 'pulse', mapImageUrl: null, initialZoom: 2, maxZoom: 8, centerLat: null, centerLng: null, popupAnimation: 'scale' });
  const [maps, setMaps] = useState<ParkMap[]>([]);
  const [newMapName, setNewMapName] = useState('');
  const [showLabels, setShowLabels] = useState(true);
  const [showPaths, setShowPaths] = useState(true);
  const [pathTol, setPathTol] = useState(20); // how far from the learnt path colours still counts as path
  const [selId, setSelId] = useState<string | null>(null);
  const [attractions, setAttractions] = useState<EntityLite[]>([]);
  const [restaurants, setRestaurants] = useState<EntityLite[]>([]);
  const [shops, setShops] = useState<EntityLite[]>([]);
  const [mapAspect, setMapAspect] = useState<number | null>(null); // natural aspect of the base map image
  const [landmarks, setLandmarks] = useState<Landmark[]>([]); // the real-world position card's draft
  const [placing, setPlacing] = useState(false); // the next click on the picture marks a landmark instead of adding a hotspot
  const [geoBusy, setGeoBusy] = useState(false);
  const [err, setErr] = useState('');
  const [panel, setPanel] = useState<'maps' | 'geo' | 'guest'>('maps'); // which settings card is showing under the map
  const canvasRef = useRef<HTMLDivElement>(null);
  const dragId = useRef<string | null>(null);
  const moved = useRef(false);
  const holdTimer = useRef<ReturnType<typeof setTimeout> | null>(null);
  const pressId = useRef<string | null>(null);
  const [modalOpen, setModalOpen] = useState(false);
  // Zoom (1–4) + pan offset (px) for the editor viewport.
  const [view, setView] = useState({ zoom: 1, x: 0, y: 0 });
  const panning = useRef(false);
  const downPos = useRef<{ x: number; y: number } | null>(null);
  const [grabbing, setGrabbing] = useState(false);
  const panStart = useRef({ sx: 0, sy: 0, px: 0, py: 0 });

  const loadEntities = useCallback(() => {
    api<EntityLite[]>('/admin/attractions').then(setAttractions).catch(() => undefined);
    api<EntityLite[]>('/admin/restaurants').then(setRestaurants).catch(() => undefined);
    api<EntityLite[]>('/admin/shops').then(setShops).catch(() => undefined);
  }, []);
  const load = useCallback(() => {
    api<Poi[]>('/admin/pois').then(setPois).catch(() => undefined);
    api<MapConfig>('/admin/map-config').then((c) => setConfig({ markerColor: c.markerColor, markerStyle: c.markerStyle, mapImageUrl: c.mapImageUrl, initialZoom: c.initialZoom ?? 2, maxZoom: c.maxZoom ?? 8, centerLat: c.centerLat ?? null, centerLng: c.centerLng ?? null, popupAnimation: c.popupAnimation ?? 'scale' })).catch(() => undefined);
    api<ParkMap[]>('/admin/maps').then(setMaps).catch(() => undefined);
    loadEntities();
  }, [loadEntities]);
  useEffect(load, [load]);

  // Drop an entity from the palette onto the map: create a hotspot at the point
  // and (for attractions/restaurants) link it, so it leaves the palette.
  async function placeEntity(data: DragEntity, lat: number, lng: number) {
    try {
      if (data.kind === 'facility') {
        const created = await api<Poi>('/admin/pois', { method: 'POST', body: JSON.stringify({ name: data.name, type: data.type, lat, lng }) });
        setPois((p) => [...p, created]); setSelId(created.id); setErr('');
        return;
      }
      const type = data.kind === 'restaurant' ? 'RESTAURANT' : data.kind === 'shop' ? 'SHOP' : 'ATTRACTION';
      const endpoint = data.kind === 'restaurant' ? 'restaurants' : data.kind === 'shop' ? 'shops' : 'attractions';
      const created = await api<Poi>('/admin/pois', { method: 'POST', body: JSON.stringify({ name: data.name, type, lat, lng }) }); // no pin picture: it shows the place's own picture
      await api(`/admin/${endpoint}/${data.id}`, { method: 'PATCH', body: JSON.stringify({ poiId: created.id }) });
      setPois((p) => [...p, created]); setSelId(created.id); setErr('');
      loadEntities();
    } catch (e) { setErr(friendlyError(e, 'Could not place that on the map.')); }
  }
  function onDrop(e: React.DragEvent) {
    e.preventDefault();
    const raw = e.dataTransfer.getData('text/plain'); if (!raw) return;
    let data: DragEntity; try { data = JSON.parse(raw); } catch { return; }
    const { lat, lng } = unproj(e.clientX, e.clientY);
    placeEntity(data, lat, lng);
  }

  const refreshMaps = () => api<ParkMap[]>('/admin/maps').then(setMaps).catch(() => undefined);
  async function addMap() {
    if (!newMapName.trim()) return;
    try { await api('/admin/maps', { method: 'POST', body: JSON.stringify({ name: newMapName.trim() }) }); setErr(''); }
    catch (e) { setErr(friendlyError(e, 'Could not add the map.')); }
    setNewMapName(''); refreshMaps();
  }
  // One-click base-map upload: make a default map if there isn't one, then pick a file.
  async function uploadBaseMap() {
    let target = maps.find((m) => m.isDefault) ?? maps[0];
    if (!target) {
      try {
        target = await api<ParkMap>('/admin/maps', { method: 'POST', body: JSON.stringify({ name: 'Park map' }) });
        setMaps((prev) => [...prev, target as ParkMap]);
      } catch (e) { setErr(friendlyError(e, 'Could not create the map.')); return; }
    }
    triggerUpload(target.id);
  }
  async function setDefaultMap(id: string) { await api(`/admin/maps/${id}/default`, { method: 'POST' }).catch((e) => setErr(friendlyError(e, 'Could not set the default map.'))); refreshMaps(); }
  async function setMapImage(id: string, url: string | null, bgColor?: string | null) {
    const body: Record<string, unknown> = { imageUrl: url };
    if (bgColor !== undefined) body.bgColor = bgColor;
    try { await api(`/admin/maps/${id}`, { method: 'PATCH', body: JSON.stringify(body) }); setErr(''); }
    catch (e) { setErr(friendlyError(e, 'Could not update the map image.')); }
    refreshMaps();
  }
  // Looks at the map picture for its walkways (the colours under the placed hotspots are what paths look like) and saves
  // the network with the map, so the app's directions follow the real paths.
  async function findPaths(id: string, imageUrl: string) {
    const places: [number, number][] = pois.map((p) => [(p.lng - PARK_BOUNDS.minLng) / (PARK_BOUNDS.maxLng - PARK_BOUNDS.minLng), (PARK_BOUNDS.maxLat - p.lat) / (PARK_BOUNDS.maxLat - PARK_BOUNDS.minLat)]);
    const t = uploadToast('Finding the walkways…');
    try {
      const { grid, cells } = await findWalkways(imageUrl, places, pathTol);
      if (cells === 0) { t.error('No walkways found. Place a few hotspots on paths, or raise the path colour match, then try again.'); return; }
      t.label('Saving the walkways…');
      await api(`/admin/maps/${id}`, { method: 'PATCH', body: JSON.stringify({ walkGrid: grid }) });
      setErr(''); refreshMaps();
      t.success('Walkways found and saved');
    } catch (e) { t.error(friendlyError(e, 'Could not find the walkways.')); }
  }
  async function clearPaths(id: string) {
    try { await api(`/admin/maps/${id}`, { method: 'PATCH', body: JSON.stringify({ walkGrid: null }) }); setErr(''); }
    catch (e) { setErr(friendlyError(e, 'Could not clear the walkways.')); }
    refreshMaps();
  }
  // The picture's position on the ground: the landmarks marked on it and their real coordinates. The fit is shown as it
  // is typed; the server works it out again from the landmarks when saved.
  const geoPoints = landmarks.map((l) => { const c = readCoords(l.coords); return c ? ({ u: l.u, v: l.v, lat: c.lat, lng: c.lng, ...(l.label.trim() ? { label: l.label.trim() } : {}) } as GeoPoint) : null; });
  const geoFit = landmarks.length >= 3 && geoPoints.every(Boolean) ? fitGeoCalibration(geoPoints as GeoPoint[]) : null;
  async function saveGeo(id: string) {
    if (!geoFit?.ok) return;
    setGeoBusy(true);
    try { await api(`/admin/maps/${id}`, { method: 'PATCH', body: JSON.stringify({ geoCalibration: { points: geoPoints } }) }); setErr(''); refreshMaps(); }
    catch (e) { setErr(friendlyError(e, 'Could not save the position.')); }
    setGeoBusy(false);
  }
  async function clearGeo(id: string) {
    setGeoBusy(true);
    try { await api(`/admin/maps/${id}`, { method: 'PATCH', body: JSON.stringify({ geoCalibration: null }) }); setErr(''); setLandmarks([]); refreshMaps(); }
    catch (e) { setErr(friendlyError(e, 'Could not clear the position.')); }
    setGeoBusy(false);
  }
  async function deleteMap(id: string) {
    if (!(await confirmDelete('Delete this map?'))) return;
    try { await api(`/admin/maps/${id}`, { method: 'DELETE' }); setErr(''); }
    catch (e) { setErr(friendlyError(e, 'Could not delete the map.')); }
    refreshMaps();
  }

  // Upload an image file → resized data URL (keeps it reasonable for the app bundle).
  const fileInputRef = useRef<HTMLInputElement>(null);
  const uploadTarget = useRef<string | null>(null);
  const uploadKind = useRef<'map' | 'spot' | 'hero'>('map');
  function triggerUpload(id: string) { uploadKind.current = 'map'; uploadTarget.current = id; fileInputRef.current?.click(); }
  function triggerSpotUpload() { uploadKind.current = 'spot'; fileInputRef.current?.click(); }
  function triggerHeroUpload() { uploadKind.current = 'hero'; fileInputRef.current?.click(); }
  // Returns the resized JPEG data URL plus the image's average colour (used to
  // fill the map screen's edges on mobile so they blend with the map).
  function resizeToDataUrl(file: File, maxDim: number, quality = 0.9): Promise<{ url: string; color: string }> {
    return new Promise((resolve, reject) => {
      const reader = new FileReader();
      reader.onload = () => {
        const img = new window.Image();
        img.onload = () => {
          const s = Math.min(1, maxDim / Math.max(img.width, img.height));
          const w = Math.round(img.width * s), h = Math.round(img.height * s);
          const canvas = document.createElement('canvas'); canvas.width = w; canvas.height = h;
          const ctx = canvas.getContext('2d')!;
          ctx.imageSmoothingEnabled = true; ctx.imageSmoothingQuality = 'high';
          ctx.drawImage(img, 0, 0, w, h);
          const url = canvas.toDataURL('image/jpeg', quality);
          let r = 0, g = 0, b = 0, n = 0;
          try {
            const d = ctx.getImageData(0, 0, w, h).data;
            const step = Math.max(1, Math.floor((w * h) / 3000)) * 4;
            for (let i = 0; i < d.length; i += step) { r += d[i]; g += d[i + 1]; b += d[i + 2]; n++; }
          } catch { n = 0; }
          const color = n ? '#' + [r, g, b].map((v) => Math.round(v / n).toString(16).padStart(2, '0')).join('') : '#a9c97f';
          resolve({ url, color });
        };
        img.onerror = reject; img.src = reader.result as string;
      };
      reader.onerror = reject; reader.readAsDataURL(file);
    });
  }
  async function onFileChange(e: React.ChangeEvent<HTMLInputElement>) {
    const file = e.target.files?.[0]; e.target.value = '';
    if (!file) return;
    if (file.size > 500 * 1024 * 1024) { alert('Please choose an image under 500 MB.'); return; }
    if (uploadKind.current === 'spot' || uploadKind.current === 'hero') {
      if (!selected) return;
      const isHero = uploadKind.current === 'hero';
      const field = isHero ? 'heroImage' : 'image';
      const t = uploadToast('Optimising image…');
      try {
        const { url } = await resizeToDataUrl(file, isHero ? 1400 : 512); // hero = detail page; marker = small
        t.label('Uploading…');
        await apiUpload(`/admin/pois/${selected.id}`, { [field]: url }, { method: 'PATCH', onProgress: (p) => t.progress(p) });
        setPois((prev) => prev.map((p) => (p.id === selected.id ? { ...p, [field]: url } : p)));
        t.success('Image updated');
      } catch (err) { t.error(friendlyError(err, 'Could not upload the image.')); }
      return;
    }
    if (uploadTarget.current) {
      const t = uploadToast('Optimising image…');
      try {
        const { url, color } = await resizeToDataUrl(file, 4096, 0.92);
        t.label('Uploading map…');
        await apiUpload(`/admin/maps/${uploadTarget.current}`, { imageUrl: url, bgColor: color }, { method: 'PATCH', onProgress: (p) => t.progress(p) });
        setErr(''); refreshMaps();
        t.success('Map uploaded');
        findPaths(uploadTarget.current, url); // the new picture's walkways, found as soon as it is up
      } catch (err) { t.error(friendlyError(err, 'Could not upload the map.')); }
    }
  }

  const bounds = PARK_BOUNDS;
  // The base map is drawn objectFit:contain inside a 7/5 canvas, so it may be
  // letterboxed. Project markers onto the *image* rectangle (not the canvas box)
  // so a pin lands on — and stays at — the exact map spot, whatever the map's
  // aspect. Values are fractions (0–1) of the canvas box.
  const imgRect = useMemo(() => {
    const a = mapAspect;
    if (!a) return { ox: 0, oy: 0, w: 1, h: 1 };
    if (a > CANVAS_ASPECT) { const h = CANVAS_ASPECT / a; return { ox: 0, oy: (1 - h) / 2, w: 1, h }; }
    const w = a / CANVAS_ASPECT; return { ox: (1 - w) / 2, oy: 0, w, h: 1 };
  }, [mapAspect]);
  const proj = (p: { lat: number; lng: number }) => {
    const fx = (p.lng - bounds.minLng) / (bounds.maxLng - bounds.minLng);
    const fy = (bounds.maxLat - p.lat) / (bounds.maxLat - bounds.minLat);
    return { left: (imgRect.ox + fx * imgRect.w) * 100, top: (imgRect.oy + fy * imgRect.h) * 100 };
  };
  // The picture can be dragged around but never off its own edges, so the editor's background never shows past it. Where the
  // picture is smaller than the editor (zoomed out) it stays centred.
  const clampPan = (x: number, y: number, z: number, w: number, h: number) => {
    const bound = (v: number, size: number, o: number, len: number) => {
      const hi = -o * z * size; // the picture's near edge meets the editor's near edge
      const lo = size - (o + len) * z * size; // its far edge meets the far edge
      return len * z * size <= size ? (size - (2 * o + len) * z * size) / 2 : Math.min(hi, Math.max(lo, v));
    };
    return { x: bound(x, w, imgRect.ox, imgRect.w), y: bound(y, h, imgRect.oy, imgRect.h) };
  };
  const unproj = (clientX: number, clientY: number) => {
    const r = canvasRef.current!.getBoundingClientRect();
    // Undo the zoom/pan transform to get the point in un-transformed canvas space,
    // then map it through the image rectangle so drops land on the exact spot.
    const cx = (clientX - r.left - view.x) / view.zoom;
    const cy = (clientY - r.top - view.y) / view.zoom;
    const fx = Math.min(1, Math.max(0, (cx / r.width - imgRect.ox) / imgRect.w));
    const fy = Math.min(1, Math.max(0, (cy / r.height - imgRect.oy) / imgRect.h));
    return { lat: bounds.maxLat - fy * (bounds.maxLat - bounds.minLat), lng: bounds.minLng + fx * (bounds.maxLng - bounds.minLng) };
  };
  // The same, as fractions across and down the picture itself (what a landmark is stored as).
  const unprojFraction = (clientX: number, clientY: number) => {
    const r = canvasRef.current!.getBoundingClientRect();
    const cx = (clientX - r.left - view.x) / view.zoom;
    const cy = (clientY - r.top - view.y) / view.zoom;
    return {
      fx: Math.min(1, Math.max(0, (cx / r.width - imgRect.ox) / imgRect.w)),
      fy: Math.min(1, Math.max(0, (cy / r.height - imgRect.oy) / imgRect.h)),
    };
  };
  // Zoom toward a point (px within the canvas), keeping that point stable.
  function zoomAt(px: number, py: number, factor: number) {
    setView((v) => {
      const r = canvasRef.current?.getBoundingClientRect();
      const w = r?.width ?? 1, h = r?.height ?? 1;
      const nz = Math.min(4, Math.max(1, +(v.zoom * factor).toFixed(3)));
      const contentX = (px - v.x) / v.zoom, contentY = (py - v.y) / v.zoom;
      return { zoom: nz, ...clampPan(px - contentX * nz, py - contentY * nz, nz, w, h) };
    });
  }
  function zoomCenter(factor: number) { const r = canvasRef.current?.getBoundingClientRect(); zoomAt((r?.width ?? 0) / 2, (r?.height ?? 0) / 2, factor); }
  function onWheelZoom(e: React.WheelEvent) { const r = canvasRef.current!.getBoundingClientRect(); zoomAt(e.clientX - r.left, e.clientY - r.top, e.deltaY < 0 ? 1.15 : 1 / 1.15); }
  function onCanvasPointerDown(e: React.PointerEvent) {
    moved.current = false;
    downPos.current = { x: e.clientX, y: e.clientY }; // a press that travels is a drag, never a click
    // On a phone or tablet one finger scrolls the page until the picture is zoomed in; a mouse can always drag it.
    if (e.pointerType === 'touch' && view.zoom <= 1) return;
    panning.current = true; setGrabbing(true);
    panStart.current = { sx: e.clientX, sy: e.clientY, px: view.x, py: view.y };
  }
  // Fill the width of the editor with the picture (a phone-shaped map is a narrow strip until it is), then drag it up and down.
  function fitToWidth() {
    const r = canvasRef.current?.getBoundingClientRect(); if (!r) return;
    const z = Math.min(4, Math.max(1, +(1 / imgRect.w).toFixed(3)));
    setView({ zoom: z, ...clampPan(-imgRect.ox * r.width * z, 0, z, r.width, r.height) });
  }

  const selected = pois.find((p) => p.id === selId) ?? null;
  // The attraction, restaurant or shop a pin stands for: the app shows its featured picture on the pin unless the pin has its own.
  const placeByPoi = useMemo(() => {
    const m = new Map<string, { kind: string; name: string; heroImage: string | null }>();
    for (const a of attractions) if (a.poiId) m.set(a.poiId, { kind: 'attraction', name: a.name, heroImage: a.heroImage ?? null });
    for (const r of restaurants) if (r.poiId) m.set(r.poiId, { kind: 'restaurant', name: r.name, heroImage: r.heroImage ?? null });
    for (const sh of shops) if (sh.poiId) m.set(sh.poiId, { kind: 'shop', name: sh.name, heroImage: sh.heroImage ?? null });
    return m;
  }, [attractions, restaurants, shops]);
  const markerOf = (p: Poi) => (p.image || placeByPoi.get(p.id)?.heroImage || null);
  // A phone-shaped picture opens filling the editor's width, so there are no bars at its sides to drag around in.
  useEffect(() => { if (mapAspect && imgRect.w < 0.9) fitToWidth(); }, [mapAspect]); // eslint-disable-line react-hooks/exhaustive-deps

  async function createAt(clientX: number, clientY: number) {
    const { lat, lng } = unproj(clientX, clientY);
    try {
      const created = await api<Poi>('/admin/pois', { method: 'POST', body: JSON.stringify({ name: 'New hotspot', type: 'INFO', lat, lng }) });
      setPois((p) => [...p, created]); setSelId(created.id); setErr('');
    } catch (e) { setErr(friendlyError(e, 'Could not add the hotspot.')); }
  }
  const isMapSpot = (e: React.MouseEvent) => {
    // the canvas, the grid overlay or the base-map picture itself: not a pin or a button on top of it
    const t = e.target as HTMLElement;
    return t === canvasRef.current || t.classList.contains('grid') || t.tagName === 'IMG';
  };
  // A single click does nothing to the map, so dragging it, or a stray click, never leaves a marker behind. The one exception is
  // while "Mark on picture" is on: that mode exists to take the next click as a landmark.
  function onCanvasClick(e: React.MouseEvent) {
    if (moved.current) { moved.current = false; return; }
    if (!isMapSpot(e)) return;
    if (placing) { // a landmark for the real-world position, not a hotspot
      const { fx, fy } = unprojFraction(e.clientX, e.clientY);
      setLandmarks((l) => [...l, { key: `n${Date.now()}`, u: fx, v: fy, label: '', coords: '' }]);
      setPlacing(false);
    }
  }
  // Adding a hotspot takes a deliberate double-click on an empty spot.
  function onCanvasDoubleClick(e: React.MouseEvent) {
    if (placing || moved.current || !isMapSpot(e)) return;
    createAt(e.clientX, e.clientY);
  }
  function onPointerMove(e: React.PointerEvent) {
    const d = downPos.current;
    if (d && !moved.current && Math.hypot(e.clientX - d.x, e.clientY - d.y) > 4) moved.current = true;
    if (dragId.current) {
      moved.current = true;
      const { lat, lng } = unproj(e.clientX, e.clientY);
      setPois((prev) => prev.map((p) => (p.id === dragId.current ? { ...p, lat, lng } : p)));
      return;
    }
    if (panning.current) {
      const r = canvasRef.current!.getBoundingClientRect();
      moved.current = true;
      const c = clampPan(panStart.current.px + (e.clientX - panStart.current.sx), panStart.current.py + (e.clientY - panStart.current.sy), view.zoom, r.width, r.height);
      setView((v) => ({ ...v, x: c.x, y: c.y }));
    }
  }
  function onPointerUp() {
    if (holdTimer.current) { clearTimeout(holdTimer.current); holdTimer.current = null; }
    downPos.current = null;
    if (panning.current) { panning.current = false; setGrabbing(false); return; }
    const id = dragId.current;
    dragId.current = null;
    if (id) {
      const p = pois.find((x) => x.id === id);
      if (p) api(`/admin/pois/${id}`, { method: 'PATCH', body: JSON.stringify({ lat: p.lat, lng: p.lng }) }).catch(() => undefined);
      return;
    }
    // A short tap on a pin (no drag) opens its editor popup.
    if (pressId.current) { setSelId(pressId.current); setModalOpen(true); pressId.current = null; }
  }

  async function patchSel(patch: Partial<Poi>) {
    if (!selected) return;
    setPois((prev) => prev.map((p) => (p.id === selected.id ? { ...p, ...patch } : p)));
    try { await api(`/admin/pois/${selected.id}`, { method: 'PATCH', body: JSON.stringify(patch) }); setErr(''); }
    catch (e) { setErr(friendlyError(e, 'Could not save the change.')); }
  }
  async function removeSel() {
    if (!selected) return;
    if (!(await confirmDelete(`Delete hotspot “${selected.name}”? It will disappear from the app map.`))) return;
    try {
      await api(`/admin/pois/${selected.id}`, { method: 'DELETE' });
      setPois((prev) => prev.filter((p) => p.id !== selected.id));
      setSelId(null); setErr('');
      loadEntities(); // any attraction/restaurant that was linked returns to the palette
    } catch (e) { setErr(friendlyError(e, 'Could not delete the hotspot.')); }
  }
  // Wipe every hotspot from the map. Deleting each POI also unlinks its
  // attraction/restaurant/shop, so they all return to the palette to re-place.
  async function clearAllHotspots() {
    if (pois.length === 0) return;
    if (!(await confirmDelete(`Remove all ${pois.length} hotspots from the map? Attractions, restaurants and shops will return to the palette so you can place them again. This can’t be undone.`))) return;
    try {
      await Promise.all(pois.map((p) => api(`/admin/pois/${p.id}`, { method: 'DELETE' })));
      setPois([]); setSelId(null); setModalOpen(false); setErr('');
      loadEntities();
    } catch (e) { setErr(friendlyError(e, 'Could not clear all hotspots.')); load(); }
  }
  async function saveConfig(patch: Partial<MapConfig>) {
    const next = { ...config, ...patch };
    setConfig(next);
    await api('/admin/map-config', { method: 'PATCH', body: JSON.stringify(patch) }).catch(() => undefined);
  }
  // Capture the point currently at the centre of the editor as the app's initial centre.
  function setCentreToView() {
    const r = canvasRef.current?.getBoundingClientRect(); if (!r) return;
    const { lat, lng } = unproj(r.left + r.width / 2, r.top + r.height / 2);
    saveConfig({ centerLat: lat, centerLng: lng });
  }

  const entrance = pois.find((p) => p.type === 'ENTRANCE');
  const custPos = entrance ? proj(entrance) : { left: 50, top: 72 };
  const defaultMap = maps.find((m) => m.isDefault) ?? null;
  const walkPreview = useMemo(() => (defaultMap?.walkGrid ? walkGridPreview(defaultMap.walkGrid) : null), [defaultMap?.walkGrid]);
  // The saved landmarks become the draft whenever the saved position changes (a different map, a save, a new picture).
  const savedGeoKey = JSON.stringify(defaultMap?.geoCalibration?.points ?? null);
  useEffect(() => {
    const saved = (JSON.parse(savedGeoKey) as GeoPoint[] | null) ?? [];
    setLandmarks(saved.map((p, i) => ({ key: `s${i}`, u: p.u, v: p.v, label: p.label ?? '', coords: `${p.lat}, ${p.lng}` })));
    setPlacing(false);
  }, [savedGeoKey, defaultMap?.id]);
  const geoSaved = defaultMap?.geoCalibration ?? null;
  const geoUnsaved = JSON.stringify(geoPoints) !== JSON.stringify(geoSaved?.points.map((p) => ({ u: p.u, v: p.v, lat: p.lat, lng: p.lng, ...(p.label ? { label: p.label } : {}) })) ?? []);

  return (
    <div>
      <div className="page-actions">
        <div><h1>Map &amp; Hotspots</h1><p className="subtitle" style={{ margin: 0 }}>Place the park's attractions, food and facilities on the map picture, and set how the app's map starts.</p></div>
        <div style={{ display: 'flex', gap: 16, flexWrap: 'wrap' }}>
          <label className="checkline"><input type="checkbox" checked={showPaths} onChange={(e) => setShowPaths(e.target.checked)} /> Show walkways</label>
          <label className="checkline"><input type="checkbox" checked={showLabels} onChange={(e) => setShowLabels(e.target.checked)} /> Show labels</label>
        </div>
      </div>
      {err && <div className="error" onClick={() => setErr('')} style={{ cursor: 'pointer' }}>{err}</div>}

      <div className="mapedit">
        {/* Map on the left, place-on-map palette on the right. */}
        <div style={{ display: 'flex', gap: 16, alignItems: 'stretch', flexWrap: 'wrap' }}>
        <div style={{ position: 'relative', flex: '1 1 440px', minWidth: 0 }}>
          <div className="maptips">
            <span>Drag the map to move it</span>
            <span>Scroll to zoom</span>
            <span><b>Double-click</b> an empty spot to add a hotspot</span>
            <span>Tap a hotspot to edit</span>
            <span>Press and hold a hotspot to move it</span>
            <button className="tbtn" onClick={fitToWidth} title="Zoom so the picture fills the width of the editor">Fit to width</button>
          </div>
          <div ref={canvasRef} className="mapcanvas" style={{ overflow: 'hidden', background: defaultMap?.bgColor || '#1d2736', touchAction: view.zoom > 1 ? 'none' : 'pan-y', cursor: placing ? 'crosshair' : grabbing ? 'grabbing' : 'grab' }} onClick={onCanvasClick} onDoubleClick={onCanvasDoubleClick} onPointerDown={onCanvasPointerDown} onPointerMove={onPointerMove} onPointerUp={onPointerUp} onPointerLeave={onPointerUp} onWheel={onWheelZoom} onDragOver={(e) => e.preventDefault()} onDrop={onDrop}>
            <div style={{ position: 'absolute', inset: 0, transformOrigin: '0 0', transform: `translate(${view.x}px, ${view.y}px) scale(${view.zoom})` }}>
            {defaultMap?.imageUrl && <img src={defaultMap.imageUrl} alt="" draggable={false} onLoad={(e) => { const t = e.currentTarget; if (t.naturalWidth && t.naturalHeight) setMapAspect(t.naturalWidth / t.naturalHeight); }} style={{ position: 'absolute', inset: 0, width: '100%', height: '100%', objectFit: 'contain' }} />}
            {showPaths && walkPreview && (
              <img src={walkPreview} alt="" draggable={false} style={{ position: 'absolute', left: `${imgRect.ox * 100}%`, top: `${imgRect.oy * 100}%`, width: `${imgRect.w * 100}%`, height: `${imgRect.h * 100}%`, pointerEvents: 'none' }} />
            )}
            <div className="grid" />
            {pois.map((p) => {
              const { left, top } = proj(p);
              return (
                <div key={p.id}>
                  <div
                    className={`hot ${selId === p.id ? 'sel' : ''}`}
                    style={{ left: `${left}%`, top: `${top}%`, background: colorOf(p) }}
                    onPointerDown={(e) => {
                      e.stopPropagation();
                      pressId.current = p.id; moved.current = false;
                      // Press and hold to pick the pin up; a quick tap opens the popup.
                      holdTimer.current = setTimeout(() => { dragId.current = p.id; setSelId(p.id); }, 260);
                    }}
                    onClick={(e) => e.stopPropagation()}
                    title={p.name}
                  >{markerOf(p) ? <img src={markerOf(p)!} alt="" /> : p.type[0]}</div>
                  {showLabels && <div className="hotlabel" style={{ left: `${left}%`, top: `${top}%` }}>{p.name}</div>}
                </div>
              );
            })}
            {/* Landmarks for the real-world position */}
            {landmarks.map((l, i) => (
              <div key={l.key} title={l.label || `Landmark ${i + 1}`} style={{ position: 'absolute', left: `${(imgRect.ox + l.u * imgRect.w) * 100}%`, top: `${(imgRect.oy + l.v * imgRect.h) * 100}%`, transform: 'translate(-50%, -50%)', pointerEvents: 'none', width: 22, height: 22, borderRadius: 4, background: '#d6336c', border: '2px solid #fff', boxShadow: '0 1px 4px rgba(0,0,0,.4)', color: '#fff', fontSize: 12, fontWeight: 800, display: 'grid', placeItems: 'center', zIndex: 4 }}>{i + 1}</div>
            ))}
            {/* Customer marker preview */}
            <div className="custmark" style={{ left: `${custPos.left}%`, top: `${custPos.top}%`, background: config.markerColor, boxShadow: `0 0 0 6px ${config.markerColor}40` }} />
            </div>{/* /zoom-pan transform */}
          </div>
          {/* Zoom controls */}
          <div style={{ position: 'absolute', top: 10, right: 10, display: 'flex', flexDirection: 'column', gap: 6, zIndex: 5 }}>
            <button className="tbtn" style={{ width: 34, height: 34, padding: 0, fontSize: 18, lineHeight: 1 }} onClick={() => zoomCenter(1.3)} title="Zoom in">＋</button>
            <button className="tbtn" style={{ width: 34, height: 34, padding: 0, fontSize: 18, lineHeight: 1 }} onClick={() => zoomCenter(1 / 1.3)} title="Zoom out">－</button>
            <button className="tbtn" style={{ width: 34, height: 34, padding: 0, fontSize: 15, lineHeight: 1 }} onClick={() => setView({ zoom: 1, x: 0, y: 0 })} title="Reset view">⤢</button>
          </div>
          <p className="maphint">🟦 The ringed marker previews the guest’s “you are here” marker. Hotspots are coloured by type unless overridden.</p>
        </div>

        {/* Place-on-map palette — right column beside the map. Drag onto the map. */}
        <div className="editcard" style={{ flex: '0 0 300px', maxWidth: '100%', display: 'flex', flexDirection: 'column', alignSelf: 'stretch' }}>
          <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 8, flexWrap: 'wrap', marginBottom: 10 }}>
            <h3 style={{ margin: 0 }}>Place on map</h3>
            <span style={{ fontSize: 12, color: 'var(--muted)' }}>{pois.length} hotspot{pois.length === 1 ? '' : 's'} · <button className="tbtn danger" style={{ padding: '3px 9px' }} onClick={clearAllHotspots} disabled={pois.length === 0}>Clear all</button></span>
          </div>
          <div style={{ display: 'flex', flexWrap: 'wrap', alignContent: 'flex-start', gap: 6, overflowY: 'auto' }}>
            {attractions.filter((a) => !a.poiId && !a.insidePoiId).length === 0 && restaurants.filter((r) => !r.poiId && !r.insidePoiId).length === 0 && shops.filter((s) => !s.poiId && !s.insidePoiId).length === 0 && (
              <span style={{ color: 'var(--muted)', fontSize: 13 }}>All attractions, restaurants &amp; shops are placed. ✓</span>
            )}
            {attractions.filter((a) => !a.poiId && !a.insidePoiId).map((a) => (
              <span key={a.id} draggable style={dragChipStyle}
                onDragStart={(e) => e.dataTransfer.setData('text/plain', JSON.stringify({ kind: 'attraction', id: a.id, name: a.name, heroImage: a.heroImage } as DragEntity))}>🎭 {a.name}</span>
            ))}
            {restaurants.filter((r) => !r.poiId && !r.insidePoiId).map((r) => (
              <span key={r.id} draggable style={dragChipStyle}
                onDragStart={(e) => e.dataTransfer.setData('text/plain', JSON.stringify({ kind: 'restaurant', id: r.id, name: r.name, heroImage: r.heroImage } as DragEntity))}>🍴 {r.name}</span>
            ))}
            {shops.filter((s) => !s.poiId && !s.insidePoiId).map((s) => (
              <span key={s.id} draggable style={dragChipStyle}
                onDragStart={(e) => e.dataTransfer.setData('text/plain', JSON.stringify({ kind: 'shop', id: s.id, name: s.name, heroImage: s.heroImage } as DragEntity))}>🛍️ {s.name}</span>
            ))}
            <span style={{ flexBasis: '100%', height: 1, background: 'var(--line)', margin: '4px 0' }} />
            {cats.categories.map(({ key: type, label, emoji }) => (
              <span key={type} draggable style={dragChipStyle}
                onDragStart={(e) => e.dataTransfer.setData('text/plain', JSON.stringify({ kind: 'facility', type, name: label } as DragEntity))}>{emoji} {label}</span>
            ))}
          </div>
        </div>
        </div>{/* /map + palette row */}

        {/* Settings cards — a responsive row above the full-width map. */}
        <div className="segtabs" role="tablist" aria-label="Map settings">
          <button role="tab" aria-selected={panel === 'maps'} className={`segtab ${panel === 'maps' ? 'active' : ''}`} onClick={() => setPanel('maps')}>Base maps &amp; walkways</button>
          <button role="tab" aria-selected={panel === 'geo'} className={`segtab ${panel === 'geo' ? 'active' : ''}`} onClick={() => setPanel('geo')}>
            Real-world position <span className={`segdot ${geoSaved ? 'ok' : ''}`} title={geoSaved ? 'Set' : 'Not set'} />
          </button>
          <button role="tab" aria-selected={panel === 'guest'} className={`segtab ${panel === 'guest' ? 'active' : ''}`} onClick={() => setPanel('guest')}>Guest app view</button>
        </div>
        <div className="mapcards">
          <div className="editcard" hidden={panel !== 'maps'}>
            <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 8 }}>
              <h3 style={{ margin: 0 }}>Base maps</h3>
              <button className="primary" onClick={uploadBaseMap}>⬆ Upload map image</button>
            </div>
            <p style={{ color: 'var(--muted)', fontSize: 13, margin: '10px 0 8px', lineHeight: 1.5 }}>The <b>default</b> map is what the mobile app shows.</p>
            <details className="helpbox">
              <summary>Picture size and format</summary>
              For the illustrated 3D look, use a <b>portrait, phone-shaped</b> image (about <b>9:19.5</b>, e.g. <b>1440&nbsp;×&nbsp;3120&nbsp;px</b> or larger) so it
              fills the screen edge-to-edge with no cropping. Up to <b>4096&nbsp;px</b> on the longest edge is kept for sharpness when guests zoom in;
              <b> PNG or JPG</b>, up to <b>500&nbsp;MB</b>. Large originals are optimised automatically in your browser before upload, so only a
              lightweight version is stored and sent to phones.
            </details>
            <div style={{ display: 'grid', gap: 8 }}>
              {maps.length === 0 && <p style={{ color: 'var(--muted)', fontSize: 13, margin: 0 }}>No maps yet — add one below.</p>}
              {maps.map((m) => (
                <div key={m.id} className={`maprow ${m.isDefault ? 'on' : ''}`}>
                  <div className="mapthumb">{m.imageUrl ? <img src={m.imageUrl} alt="" /> : <span>No picture</span>}</div>
                  <div style={{ minWidth: 0 }}>
                    <div style={{ display: 'flex', alignItems: 'center', gap: 8, flexWrap: 'wrap' }}>
                      <b style={{ fontSize: 14.5 }}>{m.name}</b>
                      {m.isDefault ? <span className="pillbadge on">Default</span> : <button className="tbtn" onClick={() => setDefaultMap(m.id)}>Make default</button>}
                    </div>
                    <div className="maprow-url" title={m.imageUrl && !m.imageUrl.startsWith('data:') ? m.imageUrl : undefined}>{m.imageUrl ? (m.imageUrl.startsWith('data:') ? 'Uploaded picture' : m.imageUrl) : 'No picture yet (an illustrated map is shown)'}</div>
                    {m.imageUrl && <div style={{ fontSize: 12, color: m.walkGrid ? 'var(--ok)' : 'var(--muted)', marginTop: 2 }}>{m.walkGrid ? 'Walkways found: directions follow them' : 'No walkways found yet: directions cut between places'}</div>}
                    <div className="maprow-actions">
                      {m.imageUrl && <button className="tbtn" onClick={() => findPaths(m.id, m.imageUrl!)} title="Look at the picture for footpaths and roads">Find walkways</button>}
                      {m.walkGrid && <button className="tbtn" onClick={() => clearPaths(m.id)}>Clear walkways</button>}
                      <button className="tbtn" onClick={() => triggerUpload(m.id)}>Upload</button>
                      <button className="tbtn" onClick={async () => { const u = await promptText('Image URL (leave blank to remove)', m.imageUrl ?? '', 'Map image URL'); if (u !== null) setMapImage(m.id, u.trim() || null); }}>URL</button>
                      {m.imageUrl && <button className="tbtn" onClick={() => setMapImage(m.id, null, null)}>Remove picture</button>}
                      <button className="tbtn danger" onClick={() => deleteMap(m.id)} title="Delete this map">Delete</button>
                    </div>
                  </div>
                </div>
              ))}
            </div>
            <input ref={fileInputRef} type="file" accept="image/*" style={{ display: 'none' }} onChange={onFileChange} />
            <div style={{ marginTop: 12, fontSize: 12.5, color: 'var(--muted)', lineHeight: 1.5 }}>
              <b>Walkways.</b> Footpaths and roads are found from the picture, so the app&rsquo;s directions can follow them. Keep a few hotspots on paths: their colour is what a path looks like.
              <label style={{ display: 'flex', alignItems: 'center', gap: 8, marginTop: 8 }}>
                Path colour match
                <input type="range" min={10} max={34} value={pathTol} onChange={(e) => setPathTol(Number(e.target.value))} style={{ flex: 1 }} />
                <span style={{ width: 22, textAlign: 'right' }}>{pathTol}</span>
              </label>
              Higher takes in more shades as path; lower is stricter. Press <b>Find walkways</b> to apply.
            </div>
            <div style={{ display: 'flex', gap: 8, marginTop: 12 }}>
              <input value={newMapName} onChange={(e) => setNewMapName(e.target.value)} placeholder="New map name" style={{ flex: 1 }} onKeyDown={(e) => e.key === 'Enter' && addMap()} />
              <button className="primary" onClick={addMap}>Add map</button>
            </div>
          </div>

          <div className="editcard" hidden={panel !== 'geo'}>
            <h3 style={{ margin: 0 }}>Real-world position</h3>
            {!defaultMap?.imageUrl ? (
              <p className="hint" style={{ margin: '6px 0 0' }}>Upload a map picture first.</p>
            ) : (
              <>
                <p style={{ margin: '8px 0 4px', fontSize: 13, fontWeight: 700, color: geoSaved ? 'var(--ok)' : 'var(--muted)' }}>
                  {geoSaved
                    ? `Set from ${geoSaved.points.length} landmarks: the picture covers ${geoSaved.metresAcross} m × ${geoSaved.metresDown} m, typically ${geoSaved.rmsMetres} m out (worst ${geoSaved.maxMetres} m)`
                    : 'Not set: the app assumes the picture covers a fixed patch of ground, so a guest’s dot can land in the wrong place'}
                </p>
                <p style={{ color: 'var(--muted)', fontSize: 12.5, lineHeight: 1.5, margin: '0 0 10px' }}>
                  Tell the app where the picture really is. Pick <b>3 to 6 landmarks</b> you can find on Google Maps (the entrance, a car park corner, the arena),
                  spread across the picture and not in a line. For each: press <b>Mark on picture</b>, click the landmark, then in Google Maps right-click the same
                  spot, click the numbers at the top of the menu to copy them, and paste them here. Your hotspots stay exactly where they are on the picture.
                </p>
                <div style={{ display: 'grid', gap: 8 }}>
                  {landmarks.map((l, i) => {
                    const typed = l.coords.trim() !== '';
                    const bad = typed && !readCoords(l.coords);
                    const err = geoFit?.ok ? geoFit.calibration.errors[i] : undefined;
                    return (
                      <div key={l.key} style={{ display: 'grid', gridTemplateColumns: '26px 1fr 1.4fr auto', gap: 6, alignItems: 'center' }}>
                        <span style={{ width: 22, height: 22, borderRadius: 4, background: '#d6336c', color: '#fff', fontSize: 12, fontWeight: 800, display: 'grid', placeItems: 'center' }}>{i + 1}</span>
                        <input value={l.label} placeholder="Name (optional)" onChange={(e) => setLandmarks((all) => all.map((x) => (x.key === l.key ? { ...x, label: e.target.value } : x)))} />
                        <input value={l.coords} placeholder="54.67349, -1.68041" aria-invalid={bad} style={bad ? { borderColor: 'var(--danger)' } : undefined} onChange={(e) => setLandmarks((all) => all.map((x) => (x.key === l.key ? { ...x, coords: e.target.value } : x)))} />
                        <button className="tbtn danger" onClick={() => setLandmarks((all) => all.filter((x) => x.key !== l.key))} title="Remove this landmark">✕</button>
                        {(bad || err !== undefined) && (
                          <span style={{ gridColumn: '2 / 5', fontSize: 11.5, color: bad ? 'var(--danger)' : err! > 25 ? 'var(--warn)' : 'var(--muted)' }}>
                            {bad ? 'Paste the latitude and longitude, like 54.67349, -1.68041' : err! > 25 ? `${err} m out: check this one is the same spot on both` : `${err} m out`}
                          </span>
                        )}
                      </div>
                    );
                  })}
                </div>
                {geoFit && !geoFit.ok && <p style={{ color: 'var(--danger)', fontSize: 12.5, margin: '10px 0 0' }}>{geoFit.error}</p>}
                {geoFit?.ok && geoFit.calibration.maxMetres > 25 && <p style={{ color: 'var(--warn)', fontSize: 12.5, margin: '10px 0 0' }}>One landmark is a long way from where the others say it should be. A mistyped number or a mis-click is the usual cause.</p>}
                <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap', marginTop: 12 }}>
                  <button className={placing ? 'primary' : 'tbtn'} onClick={() => setPlacing((p) => !p)} disabled={landmarks.length >= 12}>{placing ? 'Click the landmark on the picture…' : '＋ Mark on picture'}</button>
                  <button className="primary" disabled={!geoFit?.ok || !geoUnsaved || geoBusy} onClick={() => defaultMap && saveGeo(defaultMap.id)}>{geoBusy ? 'Saving…' : 'Save position'}</button>
                  {geoSaved && <button className="tbtn" disabled={geoBusy} onClick={() => defaultMap && clearGeo(defaultMap.id)}>Clear</button>}
                </div>
                {landmarks.length > 0 && landmarks.length < 3 && <p className="hint" style={{ margin: '8px 0 0' }}>Mark at least 3 landmarks.</p>}
              </>
            )}
          </div>


          <div className="editcard" hidden={panel !== 'guest'}>
            <h3>Guest marker &amp; map</h3>
            <div className="form-row" style={{ marginBottom: 12 }}><label>Marker colour</label>
              <div className="swatches">
                {PALETTE.map((c) => <button key={c} className={`swatch-btn ${config.markerColor === c ? 'on' : ''}`} style={{ background: c }} onClick={() => saveConfig({ markerColor: c })} />)}
              </div>
            </div>
            <div className="form-row" style={{ marginBottom: 12 }}><label>Marker style</label>
              <select value={config.markerStyle} onChange={(e) => saveConfig({ markerStyle: e.target.value })}>
                <option value="pulse">Pulsing dot</option><option value="dot">Solid dot</option><option value="pin">Pin</option>
              </select>
            </div>
            <p style={{ color: 'var(--muted)', fontSize: 12, margin: 0 }}>Manage the base map image under the <b>Base maps &amp; walkways</b> tab.</p>
          </div>

          <div className="editcard" hidden={panel !== 'guest'}>
            <h3 style={{ margin: 0 }}>Initial mobile view</h3>
            <p className="hint" style={{ margin: '6px 0 12px' }}>How the map first appears in the app. Guests can still pinch-zoom and pan.</p>
            <div style={{ display: 'grid', gap: 12 }}>
              <div className="form-row"><label>Initial zoom ({(config.initialZoom ?? 2).toFixed(1)}×)</label>
                <input type="range" min={1} max={config.maxZoom ?? 8} step={0.5} value={config.initialZoom ?? 2} onChange={(e) => saveConfig({ initialZoom: Number(e.target.value) })} />
              </div>
              <div className="form-row"><label>Maximum zoom ({(config.maxZoom ?? 8).toFixed(1)}×)</label>
                <input type="range" min={2} max={12} step={0.5} value={config.maxZoom ?? 8} onChange={(e) => saveConfig({ maxZoom: Number(e.target.value) })} />
              </div>
              <div className="form-row"><label>Marker popup animation</label>
                <select value={config.popupAnimation ?? 'scale'} onChange={(e) => saveConfig({ popupAnimation: e.target.value })}>
                  <option value="none">None</option>
                  <option value="fade">Fade</option>
                  <option value="scale">Scale (pop)</option>
                  <option value="slide">Slide up</option>
                  <option value="bounce">Bounce</option>
                </select>
              </div>
              <div>
                <button className="tbtn" onClick={setCentreToView}>◎ Set centre to current view</button>
                {config.centerLat != null && config.centerLng != null ? (
                  <div className="hint" style={{ marginTop: 6 }}>Centre: {config.centerLat.toFixed(5)}, {config.centerLng.toFixed(5)} · <button className="tbtn" style={{ padding: '2px 8px' }} onClick={() => saveConfig({ centerLat: null, centerLng: null })}>Reset to middle</button></div>
                ) : (
                  <div className="hint" style={{ marginTop: 6 }}>Centre: middle of the map. Pan/zoom the editor to the spot you want, then tap the button.</div>
                )}
              </div>
            </div>
          </div>
        </div>
      </div>

      {/* Hotspot editor popup — opens on tapping a marker */}
      {selected && modalOpen && (
        <Drawer onClose={() => setModalOpen(false)} width={420}>
            <h2 style={{ marginBottom: 8 }}>Edit hotspot</h2>
            <div style={{ display: 'grid', gap: 12 }}>
              <div className="form-row"><label>Name</label><input value={selected.name} onChange={(e) => patchSel({ name: e.target.value })} /></div>
              <div className="form-row"><label>Category</label>
                <select value={selected.type} onChange={(e) => patchSel({ type: e.target.value })}>
                  {PLACE_PIN_TYPES.map((t) => <option key={t.key} value={t.key}>{t.label}</option>)}
                  {cats.categories.map((c) => <option key={c.key} value={c.key}>{c.emoji} {c.label}</option>)}
                  {!cats.isFacility(selected.type) && !PLACE_PIN_TYPES.some((t) => t.key === selected.type) && <option value={selected.type}>{cats.labelOf(selected.type)}</option>}
                </select>
              </div>
              {selected.type === SECTION_TYPE && (
                <div className="form-row"><label>Inside this section</label>
                  <p className="hint" style={{ margin: 0 }}>
                    {insideOf(selected.id, attractions, restaurants, shops).join(', ') || 'Nothing yet. Open a restaurant, shop or attraction and choose this under “Inside a park section”.'}
                  </p>
                </div>
              )}
              <div className="form-row"><label>Zone label</label><input value={selected.mapZone ?? ''} onChange={(e) => patchSel({ mapZone: e.target.value })} /></div>
              <div className="form-row"><label>Colour</label>
                <div className="swatches">
                  {PALETTE.map((c) => <button key={c} className={`swatch-btn ${colorOf(selected) === c ? 'on' : ''}`} style={{ background: c }} onClick={() => patchSel({ color: c })} />)}
                </div>
              </div>
              <div className="form-row"><label>Marker image (fits inside the pin)</label>
                {(() => {
                  const place = placeByPoi.get(selected.id);
                  const shown = markerOf(selected);
                  const own = !!selected.image;
                  return (
                    <>
                      <div style={{ display: 'flex', alignItems: 'center', gap: 10, flexWrap: 'wrap' }}>
                        {shown
                          ? <img src={shown} alt="" style={{ width: 44, height: 44, borderRadius: '50%', objectFit: 'cover', border: '2px solid #fff', boxShadow: '0 0 0 1px var(--border)' }} />
                          : <div style={{ width: 44, height: 44, borderRadius: '50%', background: colorOf(selected), display: 'grid', placeItems: 'center', color: '#fff', fontWeight: 800 }}>{selected.type[0]}</div>}
                        <button className="tbtn" onClick={triggerSpotUpload}>{place ? 'Use a different picture' : 'Upload'}</button>
                        {own && <button className="tbtn" onClick={() => patchSel({ image: null })}>{place?.heroImage ? `Use the ${place.kind}’s picture` : 'Remove'}</button>}
                      </div>
                      <span className="hint">
                        {own
                          ? (place ? `This pin has its own picture, so it ignores ${place.name}’s picture.` : 'This pin has its own picture.')
                          : place?.heroImage
                            ? `Showing ${place.name}’s picture. It changes when that picture changes, unless you give the pin its own.`
                            : place
                              ? `${place.name} has no picture yet; when one is uploaded the pin shows it.`
                              : 'No picture: the pin shows its letter.'}
                      </span>
                    </>
                  );
                })()}
              </div>
              {/* Detail page (facility / help / first aid / shop) */}
              <div style={{ borderTop: '1px solid var(--line)', paddingTop: 12, marginTop: 2 }}>
                <div style={{ fontSize: 12, color: 'var(--muted)', fontWeight: 700, marginBottom: 8 }}>Detail page (shown when a guest taps this spot)</div>
                <div className="form-row" style={{ marginBottom: 10 }}><label>Opening hours</label><input placeholder="10:00–18:00" value={selected.openingHours ?? ''} onChange={(e) => patchSel({ openingHours: e.target.value })} /></div>
                <div className="form-row" style={{ marginBottom: 10 }}><label>Description</label><textarea value={selected.description ?? ''} onChange={(e) => patchSel({ description: e.target.value })} /></div>
                <div className="form-row"><label>Detail image (large, top of the page)</label>
                  <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
                    <div style={{ width: 90, height: 54, borderRadius: 8, overflow: 'hidden', background: 'var(--panel,#f0ece6)' }}>
                      {selected.heroImage && <img src={selected.heroImage} alt="" style={{ width: '100%', height: '100%', objectFit: 'cover' }} />}
                    </div>
                    <button className="tbtn" onClick={triggerHeroUpload}>Upload</button>
                    {selected.heroImage && <button className="tbtn" onClick={() => patchSel({ heroImage: null })}>Remove</button>}
                  </div>
                </div>
                <div className="form-row" style={{ marginTop: 10 }}>
                  <GalleryEditor images={selected.images ?? []} onChange={(next) => patchSel({ images: next })} label="Gallery photos (optional)" />
                </div>
              </div>

              <div className="form-grid">
                <div className="form-row"><label>Latitude</label><input value={selected.lat.toFixed(5)} onChange={(e) => patchSel({ lat: Number(e.target.value) || selected.lat })} /></div>
                <div className="form-row"><label>Longitude</label><input value={selected.lng.toFixed(5)} onChange={(e) => patchSel({ lng: Number(e.target.value) || selected.lng })} /></div>
              </div>
            </div>
            <div className="modal-foot" style={{ gap: 8 }}>
              <QrButton type="poi" id={selected.id} label={selected.name} />
              <button className="tbtn danger" onClick={async () => { await removeSel(); setModalOpen(false); }}>Delete</button>
              <button className="primary" onClick={() => setModalOpen(false)}>Done</button>
            </div>
          </Drawer>
      )}
    </div>
  );
}
