/** System → Backups: the shapes the API sends and how they are described to staff. */

export type SnapshotKind = 'manual' | 'auto' | 'nightly' | 'before-restore';
export interface Snapshot {
  id: string; kind: SnapshotKind; label: string | null; createdBy: string | null; size: number;
  counts: Record<string, number>; schema: string | null; createdAt: string;
}
export interface TableDiff { table: string; label: string; back: string[]; removed: string[]; changed: string[] }
export interface SnapshotDetail extends Snapshot {
  changes: TableDiff[];
  tables: { table: string; label: string; rows: number }[];
  missingPictures: number;
  sameSchema: boolean;
}
export interface RestoreResult {
  restoredFrom: string; safetySnapshotId: string; restored: Record<string, number>;
  hidden: { table: string; label: string; name: string }[]; warnings: string[];
}
export interface DbBackup { name: string; size: number; takenAt: string }
export interface DbStatus {
  available: boolean; backups: DbBackup[]; latest: DbBackup | null; health: 'ok' | 'late' | 'failed' | 'none' | 'unknown';
  lastRun: { ok: boolean; at: string; message: string } | null; keepDays: number | null; encrypted: boolean | null; offsite: boolean | null;
}

export const KIND_LABEL: Record<SnapshotKind, string> = {
  manual: 'Taken by staff', auto: 'Automatic', nightly: 'Nightly', 'before-restore': 'Safety copy',
};

/** One line saying what a snapshot is. */
export function describeSnapshot(s: Pick<Snapshot, 'kind' | 'label' | 'createdBy'>): string {
  if (s.kind === 'auto') return s.createdBy ? `Before changes by ${s.createdBy}` : 'Before staff changes';
  if (s.kind === 'nightly') return 'Nightly automatic snapshot';
  return s.label || (s.kind === 'manual' ? 'Snapshot' : 'Before a restore');
}

export function formatBytes(n: number): string {
  if (n < 1024) return `${n} B`;
  if (n < 1024 * 1024) return `${(n / 1024).toFixed(n < 10 * 1024 ? 1 : 0)} KB`;
  if (n < 1024 ** 3) return `${(n / 1024 / 1024).toFixed(1)} MB`;
  return `${(n / 1024 ** 3).toFixed(2)} GB`;
}
