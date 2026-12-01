/**
 * When to remind a guest about a show in their plan, and what to say. With a recent position for the guest, the reminder
 * comes in time to walk there ("about a 12-minute walk from you: leave by 19:43"); without one, it is the plain reminder
 * at the guest's chosen number of minutes before.
 */

/** Minutes kept in hand on top of the walk: finding a seat, a queue at the gate. */
export const LEAVE_BUFFER_MINS = 5;
/** Never earlier than this, however far away the guest seems to be. */
export const MAX_LEAD_MINS = 45;
/** A position older than this says nothing about where the guest is now. */
export const FRESH_POSITION_MINS = 20;
/** A reminder found late (a restart) is still sent up to this long after the start, then dropped. */
export const GRACE_MINUTES_PAST_START = 10;

/** How many minutes before the start the reminder is due. */
export function reminderLead(reminderMins: number, walkMins: number | null): number {
  if (walkMins == null) return reminderMins;
  return Math.max(reminderMins, Math.min(MAX_LEAD_MINS, walkMins + LEAVE_BUFFER_MINS));
}

export function reminderDue(minsUntil: number, reminderMins: number, walkMins: number | null): boolean {
  return minsUntil <= reminderLead(reminderMins, walkMins) && minsUntil >= -GRACE_MINUTES_PAST_START;
}

/** A position is used only if it is recent. */
export function freshPosition(
  p: { lat: number | null; lng: number | null; at: Date | null },
  now: Date,
): { lat: number; lng: number } | null {
  if (p.lat == null || p.lng == null || !p.at) return null;
  if (now.getTime() - p.at.getTime() > FRESH_POSITION_MINS * 60_000) return null;
  return { lat: p.lat, lng: p.lng };
}

const hhmm = (d: Date) => d.toISOString().slice(11, 16);

/**
 * The reminder's words. `start` and `ukNow` are park wall-clock times wearing a UTC label (see uk-date.ts), so their
 * difference is real minutes. `leaveBy` is empty when there is no walking time.
 */
export function reminderText(show: string, start: Date, ukNow: Date, reminderMins: number, walkMins: number | null) {
  const time = hhmm(start);
  if (walkMins == null) {
    return { title: `${show} starts soon`, body: `Starting at ${time} — ${reminderMins} min to get there.`, walk: '', leaveBy: '' };
  }
  const leave = new Date(start.getTime() - walkMins * 60_000);
  const now = leave.getTime() <= ukNow.getTime() + 60_000;
  const walk = `${walkMins}-minute`;
  return {
    title: now ? `Time to go: ${show} at ${time}` : `${show} at ${time}`,
    body: now ? `About a ${walk} walk from where you are. Leave now to be there on time.` : `About a ${walk} walk from where you are. Leave by ${hhmm(leave)}.`,
    walk: String(walkMins),
    leaveBy: now ? 'now' : hhmm(leave),
  };
}

// ---------------------------------------------------------------- heading home after the evening show

/** The heading-home message goes from the show's end until this long after it. */
export const HOME_WINDOW_MINS = 30;

/** When the show really ends: a delayed start pushes the end back by the same amount. */
export function showEnd(s: { startTime: Date; endTime: Date; revisedStart: Date | null }): Date {
  if (!s.revisedStart) return s.endTime;
  return new Date(s.endTime.getTime() + (s.revisedStart.getTime() - s.startTime.getTime()));
}

export function headingHomeDue(end: Date, ukNow: Date): boolean {
  const mins = (ukNow.getTime() - end.getTime()) / 60_000;
  return mins >= -2 && mins <= HOME_WINDOW_MINS;
}

/** The first shuttle leaving at or after `after` (HH:mm) from any stop, from the timetables. */
export function nextShuttle(
  routes: { name: string; stops: { name: string; times: string[] }[] }[],
  after: string,
): { time: string; stop: string; route: string } | null {
  let best: { time: string; stop: string; route: string } | null = null;
  for (const r of routes) {
    for (const s of r.stops) {
      for (const t of s.times) {
        if (!/^\d{2}:\d{2}$/.test(t) || t < after) continue;
        if (!best || t < best.time) best = { time: t, stop: s.name, route: r.name };
      }
    }
  }
  return best;
}

export function headingHomeText(show: string, bus: { time: string; stop: string } | null) {
  return {
    title: 'Thank you for coming tonight',
    body: bus
      ? `Heading home? The next shuttle leaves ${bus.stop} at ${bus.time}. Your way back to the car is in the app.`
      : `Heading home? Your way back to the car park, and where you parked, are in the app.`,
    show,
    bus: bus ? `${bus.time} from ${bus.stop}` : '',
  };
}
