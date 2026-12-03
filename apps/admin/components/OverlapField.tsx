import { listDays } from '../lib/programme';

/**
 * Asked every time a show time is added or edited, so it is not forgotten: can this show run alongside others? When the
 * times being saved run into another show and neither is marked, it says so.
 */
export function OverlapField({ checked, onChange, clashes }: {
  checked: boolean; onChange: (on: boolean) => void; clashes: { name: string; start: string; end: string; days?: number[] }[];
}) {
  return (
    <div className="form-row full">
      <label className="checkline" style={{ fontWeight: 600 }}>
        <input type="checkbox" checked={checked} onChange={(e) => onChange(e.target.checked)} /> Overlapping show
      </label>
      <p className="hint" style={{ margin: '4px 0 0' }}>Tick it if guests can enjoy this show alongside others. It applies to every time of this show.</p>
      {!checked && clashes.length > 0 && (
        <div className="error" role="alert" style={{ marginTop: 8 }}>
          These times run into {clashes.map((c) => `${c.name} (${c.start}–${c.end}${c.days ? ` on ${listDays(c.days)}` : ''})`).join('; ')}. Guests
          who pick both are told they clash. If they can enjoy both, tick Overlapping show.
        </div>
      )}
    </div>
  );
}
