import { createHash } from 'node:crypto';
import { gunzipSync, gzipSync } from 'node:zlib';
import { CONTENT_TABLES, type ContentTable } from './content-tables.js';
import { ukTodayStr } from '../common/uk-date.js';

/** Rows of each content table, as the database gives them (column name -> value). */
export type Tables = Record<string, Record<string, unknown>[]>;

export const SNAPSHOT_FORMAT = 'kynren-content-snapshot';

export interface SnapshotFile {
  format: typeof SNAPSHOT_FORMAT;
  version: 1;
  takenAt: string;
  /** The newest database migration when it was taken. */
  schema: string | null;
  tables: Tables;
}

export type SnapshotKind = 'manual' | 'auto' | 'nightly' | 'before-restore';
export const SNAPSHOT_KINDS: SnapshotKind[] = ['manual', 'auto', 'nightly', 'before-restore'];

export function encodeSnapshot(file: SnapshotFile): Buffer {
  return gzipSync(Buffer.from(JSON.stringify(file), 'utf8'), { level: 9 });
}

/** Reads a stored or downloaded snapshot back, refusing anything that is not one. */
export function decodeSnapshot(bytes: Uint8Array | Buffer): SnapshotFile {
  let file: any;
  try {
    const buf = Buffer.from(bytes);
    const json = buf[0] === 0x1f && buf[1] === 0x8b ? gunzipSync(buf).toString('utf8') : buf.toString('utf8');
    file = JSON.parse(json);
  } catch {
    throw new Error('This is not a readable content snapshot.');
  }
  return checkSnapshot(file);
}

export function checkSnapshot(file: any): SnapshotFile {
  if (!file || file.format !== SNAPSHOT_FORMAT || file.version !== 1 || !file.tables || typeof file.tables !== 'object') {
    throw new Error('This is not a Kynren content snapshot.');
  }
  for (const [name, rows] of Object.entries(file.tables)) {
    if (!Array.isArray(rows) || rows.some((r) => !r || typeof r !== 'object' || Array.isArray(r))) {
      throw new Error(`The snapshot's ${name} rows are damaged.`);
    }
  }
  return file as SnapshotFile;
}

/** Same content, same hash: the tables in the fixed table order, each table's rows as the database listed them (by key). */
export function hashTables(tables: Tables): string {
  const h = createHash('sha256');
  for (const t of CONTENT_TABLES) h.update(t.name).update('\u0000').update(JSON.stringify(tables[t.name] ?? null)).update('\u0001');
  return h.digest('hex');
}

export function countsOf(tables: Tables): Record<string, number> {
  const out: Record<string, number> = {};
  for (const t of CONTENT_TABLES) if (tables[t.name]) out[t.name] = tables[t.name].length;
  return out;
}

/** What people call a row: its name or title, else its key. */
export function rowTitle(table: ContentTable, row: Record<string, unknown>): string {
  for (const c of table.title) {
    const v = row[c];
    if (typeof v === 'string' && v.trim()) return v.trim();
  }
  return String(row[table.pk] ?? '');
}

/** Columns that change on every save without being content. */
const NOISE = new Set(['updatedAt', 'createdAt']);

function sameRow(a: Record<string, unknown>, b: Record<string, unknown>): boolean {
  const keys = new Set([...Object.keys(a), ...Object.keys(b)]);
  for (const k of keys) {
    if (NOISE.has(k)) continue;
    // a column added after the snapshot was taken is left as it is by a restore, so it is not a difference
    if (!(k in a) || !(k in b)) continue;
    if (JSON.stringify(a[k]) !== JSON.stringify(b[k])) return false;
  }
  return true;
}

export interface TableDiff {
  table: string;
  label: string;
  /** In the snapshot but not in the app now: a restore brings them back. */
  back: string[];
  /** In the app now but not in the snapshot: a restore removes them (or hides them if guests still use them). */
  removed: string[];
  /** In both, with different content: a restore puts the snapshot's version back. */
  changed: string[];
}

/** What restoring `snapshot` would do to the content as it is `now`. Tables the snapshot does not have are left alone. */
export function diffTables(snapshot: Tables, now: Tables): TableDiff[] {
  const out: TableDiff[] = [];
  for (const t of CONTENT_TABLES) {
    const snap = snapshot[t.name];
    if (!snap) continue;
    const cur = now[t.name] ?? [];
    const byKey = new Map(cur.map((r) => [String(r[t.pk]), r]));
    const snapKeys = new Set(snap.map((r) => String(r[t.pk])));
    const d: TableDiff = { table: t.name, label: t.label, back: [], removed: [], changed: [] };
    for (const r of snap) {
      const c = byKey.get(String(r[t.pk]));
      if (!c) d.back.push(rowTitle(t, r));
      else if (!sameRow(r, c)) d.changed.push(rowTitle(t, r));
    }
    for (const r of cur) if (!snapKeys.has(String(r[t.pk]))) d.removed.push(rowTitle(t, r));
    if (d.back.length || d.removed.length || d.changed.length) out.push(d);
  }
  return out;
}

/** Hosted pictures a snapshot points at (/api/media/<sha-256>). */
export function mediaIdsIn(tables: Tables): string[] {
  const ids = new Set<string>();
  const re = /\/api\/media\/([0-9a-f]{64})/g;
  const text = JSON.stringify(tables);
  for (const m of text.matchAll(re)) ids.add(m[1]);
  return [...ids];
}

export interface Kept { id: string; kind: string; createdAt: Date }

export const KEEP_ALL_DAYS = 7;
export const KEEP_DAILY_DAYS = 60;

/**
 * Which snapshots to delete. Ones staff took are kept until someone deletes them. The automatic ones (and the safety
 * copies taken before a restore) are all kept for 7 days, then one a day (the day's last) up to 60 days, then dropped.
 * The newest snapshot is never deleted.
 */
export function toPrune(list: Kept[], now: Date = new Date()): string[] {
  const sorted = [...list].sort((a, b) => b.createdAt.getTime() - a.createdAt.getTime());
  const newest = sorted[0]?.id;
  const seenDays = new Set<string>();
  const out: string[] = [];
  for (const s of sorted) {
    if (s.kind === 'manual' || s.id === newest) continue;
    const ageDays = (now.getTime() - s.createdAt.getTime()) / 86_400_000;
    if (ageDays <= KEEP_ALL_DAYS) continue;
    if (ageDays > KEEP_DAILY_DAYS) { out.push(s.id); continue; }
    const day = ukTodayStr(s.createdAt);
    if (seenDays.has(day)) out.push(s.id);
    else seenDays.add(day);
  }
  return out;
}

/** The night's automatic snapshot is due from 02:00 UK time, once a day. */
export function nightlyDue(lastNightly: Date | null, now: Date = new Date()): boolean {
  const hour = Number(new Intl.DateTimeFormat('en-GB', { timeZone: 'Europe/London', hour: '2-digit', hourCycle: 'h23' }).format(now));
  if (hour < 2) return false;
  return !lastNightly || ukTodayStr(lastNightly) !== ukTodayStr(now);
}
