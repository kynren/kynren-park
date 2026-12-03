import { SECTION_TYPE, type SectionPin } from '../lib/sections';

/**
 * "Inside a park section": lists a restaurant, shop or attraction under a section's one map pin (e.g. Fruma) instead
 * of giving it a pin of its own.
 */
export function SectionSelect({ pins, value, hasOwnPin, onChange }: { pins: SectionPin[]; value: string; hasOwnPin?: boolean; onChange: (id: string) => void }) {
  const sections = pins.filter((p) => p.type === SECTION_TYPE);
  return (
    <div className="form-row">
      <label htmlFor="inside-section">Inside a park section</label>
      <select id="inside-section" value={value} onChange={(e) => onChange(e.target.value)}>
        <option value="">— no, it has its own place —</option>
        {sections.map((p) => <option key={p.id} value={p.id}>{p.name}</option>)}
      </select>
      <p className="hint" style={{ marginTop: 4 }}>
        {sections.length === 0
          ? 'To use this, add a pin of the type "Park section" on App Settings → Map & Hotspots.'
          : value && hasOwnPin
            ? 'Its own map pin comes off the map when you save. Guests find it by tapping the section.'
            : 'Guests find it by tapping the section on the map.'}
      </p>
    </div>
  );
}
