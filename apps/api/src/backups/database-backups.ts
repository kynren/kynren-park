import { readFile } from 'node:fs/promises';

/**
 * The nightly full-database backups, as the server's backup script reports them. The API cannot open those backups
 * (they are encrypted to a key that is not on the server) and does not see the files themselves: the script writes a
 * small status file listing them, which is mounted read-only into the API container (docker-compose.vps.yml).
 */
export interface DatabaseBackup { name: string; size: number; takenAt: string }

export interface DatabaseBackupStatus {
  /** False when the status file cannot be read (not set up on this server, or not mounted). */
  available: boolean;
  backups: DatabaseBackup[];
  latest: DatabaseBackup | null;
  /** How the newest backup looks: ok, late (over 26 hours old), failed (the last run failed) or none. */
  health: 'ok' | 'late' | 'failed' | 'none' | 'unknown';
  lastRun: { ok: boolean; at: string; message: string } | null;
  keepDays: number | null;
  encrypted: boolean | null;
  offsite: boolean | null;
}

export const LATE_AFTER_HOURS = 26;

export function statusFile(): string {
  return process.env.BACKUP_STATUS_FILE || '/backup-status/status.json';
}

/** Turns the script's status file into what the console shows. Pure, for the tests. */
export function readStatus(raw: unknown, now: Date = new Date()): DatabaseBackupStatus {
  const s = (raw && typeof raw === 'object' ? raw : {}) as Record<string, any>;
  const backups: DatabaseBackup[] = (Array.isArray(s.backups) ? s.backups : [])
    .filter((b: any) => b && typeof b.name === 'string' && !Number.isNaN(Date.parse(b.takenAt)))
    .map((b: any) => ({ name: b.name, size: Number(b.size) || 0, takenAt: new Date(b.takenAt).toISOString() }))
    .sort((a: DatabaseBackup, b: DatabaseBackup) => b.takenAt.localeCompare(a.takenAt));
  const latest = backups[0] ?? null;
  const lastRun = s.lastRun && typeof s.lastRun === 'object' && !Number.isNaN(Date.parse(s.lastRun.at))
    ? { ok: !!s.lastRun.ok, at: new Date(s.lastRun.at).toISOString(), message: String(s.lastRun.message ?? '') }
    : null;
  let health: DatabaseBackupStatus['health'] = 'ok';
  if (lastRun && !lastRun.ok) health = 'failed';
  else if (!latest) health = 'none';
  else if (now.getTime() - Date.parse(latest.takenAt) > LATE_AFTER_HOURS * 3_600_000) health = 'late';
  return {
    available: true,
    backups,
    latest,
    health,
    lastRun,
    keepDays: typeof s.keepDays === 'number' ? s.keepDays : null,
    encrypted: typeof s.encrypted === 'boolean' ? s.encrypted : null,
    offsite: typeof s.offsite === 'boolean' ? s.offsite : null,
  };
}

export async function databaseBackups(path = statusFile()): Promise<DatabaseBackupStatus> {
  try {
    return readStatus(JSON.parse(await readFile(path, 'utf8')));
  } catch {
    return { available: false, backups: [], latest: null, health: 'unknown', lastRun: null, keepDays: null, encrypted: null, offsite: null };
  }
}
