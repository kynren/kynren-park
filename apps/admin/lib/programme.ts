/** Helpers for the Program Schedule page. */

// Ordered Monday-first for the UI; value is JS getDay() (0 = Sunday).
export const WEEKDAYS: [number, string][] = [[1, 'Monday'], [2, 'Tuesday'], [3, 'Wednesday'], [4, 'Thursday'], [5, 'Friday'], [6, 'Saturday'], [0, 'Sunday']];
export const dayName = (n: number) => WEEKDAYS.find(([d]) => d === n)?.[1] ?? '';
export const STATUSES = ['SCHEDULED', 'DELAYED', 'FULL', 'CANCELLED', 'FINISHED'];
export const statusText = (s: string) => s[0] + s.slice(1).toLowerCase();

export interface ShowTime { id: string; start: string; end: string; status: string; attraction: { id: string; name: string } }
export interface WeeklyTime extends ShowTime { dayOfWeek: number }

/** Ids of lines that repeat a show at the same start time: all but one of each. */
export function repeatedIds(rows: ShowTime[]): Set<string> {
  const seen = new Set<string>();
  const out = new Set<string>();
  for (const r of rows) {
    const k = `${r.attraction.id} ${r.start}`;
    if (seen.has(k)) out.add(r.id);
    seen.add(k);
  }
  return out;
}

/** The days of the week that have this show at this start time. */
export function daysWith(weekly: WeeklyTime[], attractionId: string, start: string): number[] {
  return WEEKDAYS.map(([d]) => d).filter((d) => weekly.some((w) => w.dayOfWeek === d && w.attraction.id === attractionId && w.start === start));
}

export interface Show { id: string; name: string; canOverlap?: boolean }
export interface TimeSpan { attraction: { id: string; name: string }; start: string; end: string }

/**
 * The other shows that run at the same time as this one, where neither is marked as overlapping: guests picking both
 * are warned of a clash.
 */
export function clashesWith<T extends TimeSpan>(rows: T[], time: { attractionId: string; start: string; end: string }, overlaps: (attractionId: string) => boolean): T[] {
  if (overlaps(time.attractionId)) return [];
  return rows.filter((r) => r.attraction.id !== time.attractionId && !overlaps(r.attraction.id) && r.start < time.end && time.start < r.end);
}

/** "Monday, Tuesday and Friday". */
export function listDays(days: number[]): string {
  const names = WEEKDAYS.filter(([d]) => days.includes(d)).map(([, n]) => n);
  return names.length < 2 ? names.join('') : `${names.slice(0, -1).join(', ')} and ${names[names.length - 1]}`;
}

/** "Friday 25 December 2026" for a YYYY-MM-DD date. */
export function longDate(ymd: string): string {
  return new Date(`${ymd}T00:00:00.000Z`).toLocaleDateString('en-GB', { weekday: 'long', day: 'numeric', month: 'long', year: 'numeric', timeZone: 'UTC' }).replace(',', '');
}
