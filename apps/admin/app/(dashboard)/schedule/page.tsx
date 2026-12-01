'use client';

import { useCallback, useEffect, useRef, useState } from 'react';
import { io, type Socket } from 'socket.io-client';
import { api, API_URL } from '../../../lib/api';
import { confirmDelete, promptText } from '../../../lib/confirm';
import { REALTIME_EVENTS, type SessionUpdatedEvent } from '@kynren/shared';
import { todayUk } from '../../../lib/dates';
import { sameShow } from '../../../lib/schedule';

interface Session {
  id: string;
  startTime: string;
  endTime: string;
  status: string;
  revisedStart: string | null;
  note: string | null;
  crowd?: string | null;
  crowdAt?: string | null;
  attractionId?: string;
  attraction: { id: string; name: string; category: string };
}

/** How full a show is, as the gate sees it. Guests see it on the show at once; nobody is sent a notification. */
const CROWD = [
  { key: 'gates-open', label: 'Gates open' },
  { key: 'filling', label: 'Filling up' },
  { key: 'few-left', label: 'Few seats left' },
] as const;
const crowdLabel = (k?: string | null) => CROWD.find((c) => c.key === k)?.label ?? null;


const fmt = (iso: string) =>
  new Date(iso).toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit', timeZone: 'UTC' });

export default function SchedulePage() {
  const [date, setDate] = useState(todayUk);
  const [sessions, setSessions] = useState<Session[]>([]);
  const [connected, setConnected] = useState(false);
  const socketRef = useRef<Socket | null>(null);

  const load = useCallback(async (d: string) => {
    const data = await api<Session[]>(`/schedule?date=${d}`);
    setSessions(data);
  }, []);

  useEffect(() => {
    load(date);
  }, [date, load]);

  // Live updates: reflect changes made by any staff member instantly.
  useEffect(() => {
    const socket = io(API_URL, { transports: ['websocket'] });
    socketRef.current = socket;
    socket.on('connect', () => {
      setConnected(true);
      socket.emit('join', { date });
    });
    socket.on('disconnect', () => setConnected(false));
    socket.on(REALTIME_EVENTS.sessionUpdated, (e: SessionUpdatedEvent) => {
      setSessions((prev) =>
        prev.map((s) =>
          sameShow(s, e) ? { ...s, id: e.id, status: e.status, revisedStart: e.revisedStart, note: e.note, crowd: e.crowd ?? null, crowdAt: e.crowdAt ?? null } : s,
        ),
      );
    });
    return () => {
      socket.disconnect();
    };
  }, [date]);

  async function setStatus(session: Session, status: string) {
    let revisedStart: string | undefined;
    let note: string | undefined;
    if (status === 'DELAYED') {
      const mins = await promptText('How many minutes?', '15', `Delay “${session.attraction.name}”`);
      if (mins === null) return;
      const n = parseInt(mins, 10);
      if (!Number.isFinite(n) || n <= 0) return;
      revisedStart = new Date(new Date(session.startTime).getTime() + n * 60000).toISOString();
      note = `Delayed by ${n} minutes.`;
    }
    if (status === 'CANCELLED') {
      if (!(await confirmDelete(`Cancel “${session.attraction.name}” at ${fmt(session.startTime)}?`, 'Cancel show?', { confirmLabel: 'Cancel show', danger: true }))) return;
      note = (await promptText('Reason (optional)', '', 'Cancellation note')) || undefined;
    }
    // Optimistic update; the socket echo will confirm.
    setSessions((prev) => prev.map((s) => (s.id === session.id ? { ...s, status } : s)));
    await api(`/schedule/${session.id}/status`, {
      method: 'PATCH',
      body: JSON.stringify({ status, revisedStart, note }),
    }).catch(() => load(date));
  }

  async function setCrowd(session: Session, crowd: string | null) {
    setSessions((prev) => prev.map((s) => (s.id === session.id ? { ...s, crowd } : s)));
    await api(`/schedule/${session.id}/crowd`, { method: 'PATCH', body: JSON.stringify({ crowd }) }).catch(() => load(date));
  }

  return (
    <div>
      <h1>Live Schedule Board</h1>
      <p className="subtitle">
        Change a show’s status and every visitor’s app updates instantly — with a push notification
        to guests who have it in their plan. “Gates open”, “Filling up” and “Few seats left” show on the show in the app,
        without a notification.
      </p>

      <div className="toolbar">
        <input type="date" value={date} onChange={(e) => setDate(e.target.value)} />
        <button className="act" onClick={() => load(date)}>Refresh</button>
        <span className="live">
          <span className="dot" style={{ background: connected ? 'var(--ok)' : 'var(--muted)' }} />
          {connected ? 'Live' : 'Reconnecting…'}
        </span>
      </div>

      <div className="board">
        {sessions.length === 0 && <div className="card">No sessions scheduled for this date.</div>}
        {sessions.map((s) => (
          <div key={s.id} className={`session ${s.status}`}>
            <div>
              <div className="time">{fmt(s.revisedStart ?? s.startTime)}</div>
              {s.revisedStart && <div className="cat" style={{ textDecoration: 'line-through' }}>{fmt(s.startTime)}</div>}
            </div>
            <div>
              <div className="name">{s.attraction.name}</div>
              <div className="cat">{s.attraction.category.toLowerCase().replace('_', ' ')}</div>
              {s.note && <div className="hint">{s.note}</div>}
              {s.status !== 'CANCELLED' && s.status !== 'FULL' && (
                <div className="crowdrow" role="group" aria-label={`How full is ${s.attraction.name}`}>
                  <span className="cat">Guests see:</span>
                  {CROWD.map((c) => (
                    <button key={c.key} className={`crowdbtn ${s.crowd === c.key ? 'on' : ''}`} aria-pressed={s.crowd === c.key} onClick={() => setCrowd(s, s.crowd === c.key ? null : c.key)}>{c.label}</button>
                  ))}
                </div>
              )}
            </div>
            <div className="actions">
              <span className={`badge ${s.status}`}>{s.status}</span>
              {crowdLabel(s.crowd) && s.status !== 'CANCELLED' && s.status !== 'FULL' && <span className="pillbadge on">{crowdLabel(s.crowd)}</span>}
              <button className="act" onClick={() => setStatus(s, 'SCHEDULED')}>On time</button>
              <button className="act" onClick={() => setStatus(s, 'DELAYED')}>Delay</button>
              <button className="act" onClick={() => setStatus(s, 'FULL')}>Full</button>
              <button className="act" onClick={() => setStatus(s, 'CANCELLED')}>Cancel</button>
            </div>
          </div>
        ))}
      </div>
    </div>
  );
}
