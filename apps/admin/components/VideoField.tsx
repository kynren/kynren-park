'use client';

import { useRef } from 'react';

/** A short clip for the top of a page: a preview, Upload / Replace and Remove, and a hint. */
export function VideoField({
  value, onChange, onError, label, hint, maxMb = 15,
}: {
  value: string | null | undefined;
  onChange: (url: string) => void;
  onError?: (message: string) => void;
  label?: string;
  hint?: string;
  maxMb?: number;
}) {
  const ref = useRef<HTMLInputElement>(null);

  function pick(e: React.ChangeEvent<HTMLInputElement>) {
    const file = e.target.files?.[0];
    e.target.value = ''; // allow choosing the same file again
    if (!file) return;
    if (file.type !== 'video/mp4') { onError?.('Choose an MP4 video.'); return; }
    if (file.size > maxMb * 1024 * 1024) { onError?.(`That video is over ${maxMb} MB. Save a smaller copy (720p is plenty).`); return; }
    const reader = new FileReader();
    reader.onload = () => onChange(String(reader.result));
    reader.onerror = () => onError?.('Could not read that video.');
    reader.readAsDataURL(file);
  }

  return (
    <div className="imgfield">
      {label && <label>{label}</label>}
      <div className="imgfield-row">
        <div className="mediabox" style={{ width: 200, height: 120 }}>
          {value
            ? <video src={value} muted loop autoPlay playsInline style={{ width: '100%', height: '100%', objectFit: 'cover' }} />
            : <span className="imgfield-empty">No video</span>}
        </div>
        <div className="imgfield-side">
          <input ref={ref} type="file" accept="video/mp4" hidden onChange={pick} />
          <button type="button" className="tbtn" onClick={() => ref.current?.click()}>{value ? 'Replace' : 'Upload'}</button>
          {value ? <button type="button" className="tbtn danger" onClick={() => onChange('')}>Remove</button> : null}
          {hint && <span className="hint">{hint}</span>}
        </div>
      </div>
    </div>
  );
}
