import { createHash, randomInt } from 'node:crypto';

// ---------------------------------------------------------------- settings staff set for the guest app

/** Small settings for the guest features, kept in AppSetting. Not secrets. */
export const GUEST_SETTINGS = {
  helpPhone: 'guest.helpPhone', // the park's number for "Need help?" (e.g. the info desk)
  helpText: 'guest.helpText', // a line under it, e.g. "Staff in red jackets can help anywhere in the park"
  passportEnabled: 'passport.enabled',
  passportTitle: 'passport.title',
  passportReward: 'passport.reward', // what a finished passport earns, and where to claim it
} as const;

export interface GuestSettings {
  helpPhone: string;
  helpText: string;
  passportEnabled: boolean;
  passportTitle: string;
  passportReward: string;
}

export const DEFAULT_GUEST_SETTINGS: GuestSettings = {
  helpPhone: '',
  helpText: '',
  passportEnabled: false,
  passportTitle: 'Storied Lands passport',
  passportReward: '',
};

export function settingsFromRows(rows: { key: string; value: string }[]): GuestSettings {
  const v = new Map(rows.map((r) => [r.key, r.value]));
  const text = (k: string, d: string) => (v.has(k) ? v.get(k)! : d);
  return {
    helpPhone: text(GUEST_SETTINGS.helpPhone, DEFAULT_GUEST_SETTINGS.helpPhone),
    helpText: text(GUEST_SETTINGS.helpText, DEFAULT_GUEST_SETTINGS.helpText),
    passportEnabled: v.get(GUEST_SETTINGS.passportEnabled) === 'true',
    passportTitle: text(GUEST_SETTINGS.passportTitle, DEFAULT_GUEST_SETTINGS.passportTitle) || DEFAULT_GUEST_SETTINGS.passportTitle,
    passportReward: text(GUEST_SETTINGS.passportReward, DEFAULT_GUEST_SETTINGS.passportReward),
  };
}

/** Only what may be stored: trimmed, bounded text; a phone number of digits, spaces and + ( ) -. */
export function cleanSettings(input: Partial<Record<keyof GuestSettings, unknown>>): Partial<GuestSettings> {
  const out: Partial<GuestSettings> = {};
  const str = (x: unknown, max: number) => (typeof x === 'string' ? x.trim().slice(0, max) : undefined);
  if (input.helpPhone !== undefined) {
    const p = str(input.helpPhone, 30) ?? '';
    if (p && !/^\+?[0-9 ()-]{6,30}$/.test(p)) throw new Error('The help number can only have digits, spaces and + ( ) -.');
    out.helpPhone = p;
  }
  if (input.helpText !== undefined) out.helpText = str(input.helpText, 240) ?? '';
  if (input.passportEnabled !== undefined) out.passportEnabled = input.passportEnabled === true;
  if (input.passportTitle !== undefined) out.passportTitle = str(input.passportTitle, 60) ?? '';
  if (input.passportReward !== undefined) out.passportReward = str(input.passportReward, 300) ?? '';
  return out;
}

// ---------------------------------------------------------------- passport

const STAMP_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

/** A stamp's code: 10 characters, about 50 bits, so a poster's code cannot be guessed from another's. */
export function newStampCode(): string {
  let s = '';
  for (let i = 0; i < 10; i++) s += STAMP_ALPHABET[randomInt(STAMP_ALPHABET.length)];
  return s;
}

/** What the poster's QR code holds. The app's scanner reads this. */
export const stampLink = (code: string) => `kynren://stamp/${code}`;

/**
 * The app checks a scanned code against this, offline, without the codes themselves being in the app (anyone could read
 * them out of the bundle and fill their passport without walking the park).
 */
export function stampHash(code: string): string {
  return createHash('sha256').update(`kynren-stamp:${code.trim().toUpperCase()}`).digest('hex');
}

// ---------------------------------------------------------------- group plans

const GROUP_ALPHABET = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789'; // no I, L, O, 0, 1: read aloud and typed without mix-ups

/** A group code: 6 characters, about a billion of them; the API also limits how fast codes can be tried. */
export function newGroupCode(): string {
  let s = '';
  for (let i = 0; i < 6; i++) s += GROUP_ALPHABET[randomInt(GROUP_ALPHABET.length)];
  return s;
}

export function normaliseGroupCode(raw: unknown): string | null {
  if (typeof raw !== 'string') return null;
  const c = raw.trim().toUpperCase().replace(/[\s-]/g, '');
  return /^[A-Z2-9]{6}$/.test(c) ? c : null;
}

export const isDay = (d: unknown): d is string => typeof d === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(d) && !Number.isNaN(Date.parse(d));

/** Show-time ids as the app holds them: real ids or `<weekly slot>:<date>`. At most 60. */
export function cleanSessionIds(raw: unknown): string[] {
  if (!Array.isArray(raw)) return [];
  const out = new Set<string>();
  for (const x of raw) if (typeof x === 'string' && /^[A-Za-z0-9:_-]{1,80}$/.test(x)) out.add(x);
  return [...out].slice(0, 60);
}

export function cleanMeet(raw: unknown): { meetLat: number | null; meetLng: number | null; meetNote: string | null } {
  if (raw === null) return { meetLat: null, meetLng: null, meetNote: null };
  const m = (raw && typeof raw === 'object' ? raw : {}) as Record<string, unknown>;
  const lat = Number(m.lat), lng = Number(m.lng);
  if (!Number.isFinite(lat) || !Number.isFinite(lng) || Math.abs(lat) > 90 || Math.abs(lng) > 180) throw new Error('A meeting spot needs a position.');
  const note = typeof m.note === 'string' && m.note.trim() ? m.note.trim().slice(0, 120) : null;
  return { meetLat: lat, meetLng: lng, meetNote: note };
}

/** A group plan is kept until the day after its date. */
export function groupExpired(date: string, today: string): boolean {
  const d = Date.parse(`${date}T00:00:00Z`), t = Date.parse(`${today}T00:00:00Z`);
  return t - d > 86_400_000;
}

// ---------------------------------------------------------------- ratings

export const RATING_KINDS = ['attraction', 'restaurant', 'visit'] as const;
export type RatingKind = (typeof RATING_KINDS)[number];

/** The phone's random id, hashed, so the ratings table never holds anything that points at a person. */
export function deviceKeyOf(deviceId: string): string {
  return createHash('sha256').update(`kynren-rating:${deviceId}`).digest('hex');
}

export interface RatingInput { kind: RatingKind; targetId: string; date: string; deviceKey: string; stars: number; comment: string | null; recommend: boolean | null }

/** Checks a rating from the app. A visit may be rated on its day or up to 3 days after, never ahead. */
export function cleanRating(raw: any, today: string): RatingInput {
  const kind = raw?.kind;
  if (!(RATING_KINDS as readonly string[]).includes(kind)) throw new Error('Unknown kind of rating.');
  const targetId = kind === 'visit' ? '' : typeof raw?.targetId === 'string' ? raw.targetId.trim() : '';
  if (kind !== 'visit' && !/^[A-Za-z0-9_-]{1,40}$/.test(targetId)) throw new Error('What is being rated?');
  if (!isDay(raw?.date)) throw new Error('Which day was the visit?');
  const age = (Date.parse(`${today}T00:00:00Z`) - Date.parse(`${raw.date}T00:00:00Z`)) / 86_400_000;
  if (age < 0 || age > 3) throw new Error('A visit can be rated on the day or up to 3 days after.');
  const deviceId = typeof raw?.deviceId === 'string' ? raw.deviceId : '';
  if (!/^[A-Za-z0-9-]{16,64}$/.test(deviceId)) throw new Error('Missing device id.');
  const stars = Number(raw?.stars);
  if (!Number.isInteger(stars) || stars < 1 || stars > 5) throw new Error('Stars go from 1 to 5.');
  const comment = typeof raw?.comment === 'string' && raw.comment.trim() ? raw.comment.trim().slice(0, 1000) : null;
  const recommend = kind === 'visit' && typeof raw?.recommend === 'boolean' ? raw.recommend : null;
  return { kind, targetId, date: raw.date, deviceKey: deviceKeyOf(deviceId), stars, comment, recommend };
}

export interface RatingSummary {
  kind: string; targetId: string; count: number; average: number; stars: [number, number, number, number, number]; comments: number;
}

/** Averages and star counts per thing rated. */
export function summarise(rows: { kind: string; targetId: string; stars: number; comment: string | null }[]): RatingSummary[] {
  const by = new Map<string, RatingSummary>();
  for (const r of rows) {
    const k = `${r.kind}:${r.targetId}`;
    let s = by.get(k);
    if (!s) { s = { kind: r.kind, targetId: r.targetId, count: 0, average: 0, stars: [0, 0, 0, 0, 0], comments: 0 }; by.set(k, s); }
    s.count++;
    s.stars[Math.min(5, Math.max(1, r.stars)) - 1]++;
    if (r.comment) s.comments++;
  }
  for (const s of by.values()) s.average = Math.round((s.stars.reduce((a, n, i) => a + n * (i + 1), 0) / s.count) * 10) / 10;
  return [...by.values()].sort((a, b) => a.kind.localeCompare(b.kind) || b.count - a.count);
}
