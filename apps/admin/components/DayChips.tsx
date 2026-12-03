import { WEEKDAYS } from '../lib/programme';

/** Pick days of the week, one by one or all at once. [skip] leaves a day out of the choice. */
export function DayChips({ days, onChange, skip }: { days: number[]; onChange: (days: number[]) => void; skip?: number }) {
  const offered = WEEKDAYS.filter(([d]) => d !== skip);
  const all = offered.every(([d]) => days.includes(d));
  return (
    <div style={{ display: 'flex', gap: 6, flexWrap: 'wrap' }}>
      {offered.map(([n, label]) => (
        <button key={n} type="button" aria-pressed={days.includes(n)} className={`systab ${days.includes(n) ? 'active' : ''}`} style={{ padding: '7px 12px' }}
          onClick={() => onChange(days.includes(n) ? days.filter((x) => x !== n) : [...days, n])}>{label.slice(0, 3)}</button>
      ))}
      <button type="button" className="tbtn" onClick={() => onChange(all ? [] : offered.map(([d]) => d))}>{all ? 'None' : 'All days'}</button>
    </div>
  );
}
