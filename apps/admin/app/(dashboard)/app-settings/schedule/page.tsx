'use client';

import { useEffect, useState } from 'react';
import { api } from '../../../../lib/api';
import { SpecialDates } from '../../../../components/SpecialDates';
import { WeeklyProgramme } from '../../../../components/WeeklyProgramme';

export default function ScheduleAdmin() {
  const [attractions, setAttractions] = useState<{ id: string; name: string }[]>([]);
  const [tab, setTab] = useState<'weekly' | 'dates'>('weekly');
  useEffect(() => { api<{ id: string; name: string }[]>('/admin/attractions').then(setAttractions).catch(() => undefined); }, []);

  return (
    <div>
      <div className="page-actions">
        <div>
          <h1>Program Schedule</h1>
          <p className="subtitle" style={{ margin: 0 }}>The weekly programme repeats every week. Give a single date its own shows under Special dates.</p>
        </div>
      </div>
      <div role="tablist" style={{ display: 'flex', gap: 6, margin: '0 0 16px' }}>
        {([['weekly', 'Weekly programme'], ['dates', 'Special dates']] as const).map(([key, label]) => (
          <button key={key} role="tab" aria-selected={tab === key} className={`systab ${tab === key ? 'active' : ''}`} onClick={() => setTab(key)}>{label}</button>
        ))}
      </div>
      {tab === 'weekly' ? <WeeklyProgramme attractions={attractions} /> : <SpecialDates attractions={attractions} />}
    </div>
  );
}
