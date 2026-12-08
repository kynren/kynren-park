'use client';

import { useRef, useState } from 'react';

export interface ShowVideo { url: string; poster?: string; title?: string }

const MAX_MB = 15;
/** What one save can carry of videos not yet stored, as text (about 15 MB of video). */
const MAX_UNSAVED = 21_000_000;

/** A still from early in the clip, for its tile in the app. Undefined when the browser cannot read the file. */
function stillOf(src: string): Promise<string | undefined> {
  return new Promise((resolve) => {
    const video = document.createElement('video');
    const done = (still?: string) => { clearTimeout(timer); resolve(still); };
    const timer = setTimeout(() => done(), 8000);
    video.muted = true;
    video.preload = 'auto';
    video.playsInline = true;
    video.onloadedmetadata = () => { video.currentTime = Math.min(1, video.duration / 2); };
    video.onseeked = () => {
      const scale = Math.min(1, 960 / Math.max(video.videoWidth, video.videoHeight));
      const canvas = document.createElement('canvas');
      canvas.width = Math.round(video.videoWidth * scale);
      canvas.height = Math.round(video.videoHeight * scale);
      canvas.getContext('2d')?.drawImage(video, 0, 0, canvas.width, canvas.height);
      done(canvas.width ? canvas.toDataURL('image/jpeg', 0.8) : undefined);
    };
    video.onerror = () => done();
    video.src = src;
  });
}

const read = (file: File) => new Promise<string>((resolve, reject) => {
  const reader = new FileReader();
  reader.onload = () => resolve(String(reader.result));
  reader.onerror = reject;
  reader.readAsDataURL(file);
});

/** A show's videos: add, caption, reorder and remove. */
export function VideoListEditor({ videos, onChange, onError }: {
  videos: ShowVideo[];
  onChange: (next: ShowVideo[]) => void;
  onError?: (message: string) => void;
}) {
  const ref = useRef<HTMLInputElement>(null);
  const [busy, setBusy] = useState(false);

  async function pick(e: React.ChangeEvent<HTMLInputElement>) {
    const file = e.target.files?.[0];
    e.target.value = '';
    if (!file) return;
    if (file.type !== 'video/mp4') { onError?.('Choose an MP4 video.'); return; }
    if (file.size > MAX_MB * 1024 * 1024) { onError?.(`That video is over ${MAX_MB} MB. Save a smaller copy (720p is plenty).`); return; }
    setBusy(true);
    try {
      const url = await read(file);
      const unsaved = videos.reduce((n, v) => n + (v.url.startsWith('data:') ? v.url.length : 0), url.length);
      if (unsaved > MAX_UNSAVED) onError?.('Save the show first, then add the next video.');
      else onChange([...videos, { url, poster: await stillOf(url), title: '' }]);
    } catch {
      onError?.('Could not read that video.');
    }
    setBusy(false);
  }

  function move(i: number, dir: -1 | 1) {
    const next = [...videos];
    [next[i], next[i + dir]] = [next[i + dir], next[i]];
    onChange(next);
  }

  return (
    <div>
      <label>Videos</label>
      <div style={{ display: 'flex', flexWrap: 'wrap', gap: 10, marginTop: 8 }}>
        {videos.map((v, i) => (
          <div key={v.url.slice(-40)} style={{ width: 180 }}>
            <div style={{ position: 'relative', height: 102, borderRadius: 8, overflow: 'hidden', background: '#000', border: '1px solid var(--line)' }}>
              <video src={v.url} poster={v.poster} controls preload="none" style={{ width: '100%', height: '100%', objectFit: 'cover' }} />
              <div style={{ position: 'absolute', top: 3, right: 3, display: 'flex', gap: 3 }}>
                <button type="button" className="tbtn" style={{ padding: '1px 5px', fontSize: 11 }} onClick={() => move(i, -1)} disabled={i === 0}>◀</button>
                <button type="button" className="tbtn" style={{ padding: '1px 5px', fontSize: 11 }} onClick={() => move(i, 1)} disabled={i === videos.length - 1}>▶</button>
                <button type="button" className="tbtn danger" style={{ padding: '1px 5px', fontSize: 11 }} onClick={() => onChange(videos.filter((_, n) => n !== i))}>✕</button>
              </div>
            </div>
            <input aria-label="Video caption" placeholder="Caption (optional)" maxLength={80} value={v.title ?? ''} style={{ width: '100%', marginTop: 4 }}
              onChange={(e) => onChange(videos.map((x, n) => (n === i ? { ...x, title: e.target.value } : x)))} />
          </div>
        ))}
        {videos.length < 10 && (
          <button type="button" disabled={busy} onClick={() => ref.current?.click()} style={{ width: 180, height: 102, borderRadius: 8, border: '1.5px dashed var(--line)', background: 'transparent', color: 'var(--muted)', fontSize: 12, fontWeight: 700, cursor: 'pointer' }}>
            {busy ? 'Reading…' : '+ Add video'}
          </button>
        )}
        <input ref={ref} type="file" accept="video/mp4" hidden onChange={pick} />
      </div>
      <p className="hint" style={{ marginTop: 6 }}>Shown with the gallery photos under “Photos &amp; videos” on the show&rsquo;s page in the app, where they play with sound. MP4, up to {MAX_MB} MB each.</p>
    </div>
  );
}
