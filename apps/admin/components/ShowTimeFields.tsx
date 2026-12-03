import { STATUSES, statusText } from '../lib/programme';

export interface ShowTimeForm { attractionId: string; start: string; end: string; status: string }

/** Show, start, end and status: the same in the weekly programme and on a special day. */
export function ShowTimeFields({ form, attractions, lockShow, onChange }: {
  form: ShowTimeForm; attractions: { id: string; name: string }[]; lockShow?: boolean; onChange: (patch: Partial<ShowTimeForm>) => void;
}) {
  return (
    <>
      <div className="form-row full"><label htmlFor="st-show">Show</label>
        <select id="st-show" value={form.attractionId} disabled={lockShow} onChange={(e) => onChange({ attractionId: e.target.value })}>
          {attractions.map((a) => <option key={a.id} value={a.id}>{a.name}</option>)}
        </select>
      </div>
      <div className="form-row"><label htmlFor="st-start">Start (HH:MM)</label><input id="st-start" value={form.start} onChange={(e) => onChange({ start: e.target.value })} placeholder="11:00" /></div>
      <div className="form-row"><label htmlFor="st-end">End (HH:MM)</label><input id="st-end" value={form.end} onChange={(e) => onChange({ end: e.target.value })} placeholder="11:30" /></div>
      <div className="form-row full"><label htmlFor="st-status">Status</label>
        <select id="st-status" value={form.status} onChange={(e) => onChange({ status: e.target.value })}>
          {STATUSES.map((s) => <option key={s} value={s}>{statusText(s)}</option>)}
        </select>
      </div>
    </>
  );
}
