'use client';

import { useState } from 'react';
import { useShows } from '../../../../lib/useShows';
import { SpecialDates } from '../../../../components/SpecialDates';
import { WeeklyProgramme } from '../../../../components/WeeklyProgramme';

export default function ScheduleAdmin() {
  const shows = useShows();
  const [tab, setTab] = useState<'weekly' | 'dates'>('weekly');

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
      {tab === 'weekly' ? <WeeklyProgramme shows={shows} /> : <SpecialDates shows={shows} />}
    </div>
  );
}
