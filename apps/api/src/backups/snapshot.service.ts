import { ConflictException, Injectable, Logger, NotFoundException, OnModuleDestroy, OnModuleInit } from '@nestjs/common';
import { PrismaService } from '../prisma/prisma.service.js';
import { CONTENT_TABLES, ident, type ContentTable } from './content-tables.js';
import {
  SNAPSHOT_FORMAT, countsOf, decodeSnapshot, diffTables, encodeSnapshot, hashTables, mediaIdsIn, nightlyDue, rowTitle,
  toPrune, type SnapshotFile, type SnapshotKind, type Tables,
} from './snapshot.logic.js';
import { ukTodayStr } from '../common/uk-date.js';

/** At most one automatic "before changes" snapshot in this long. */
export const AUTO_GAP_MS = 15 * 60_000;
const TICK_MS = 30 * 60_000;

/** A snapshot as listed (without its content). */
const LISTED = { id: true, kind: true, label: true, createdBy: true, size: true, counts: true, schema: true, createdAt: true } as const;

export interface RestoreResult {
  restoredFrom: string;
  safetySnapshotId: string;
  /** Rows written per table. */
  restored: Record<string, number>;
  /** Rows not in the snapshot that guests still use, hidden instead of deleted. */
  hidden: { table: string; label: string; name: string }[];
  warnings: string[];
}

type Tx = Pick<PrismaService, '$queryRawUnsafe' | '$executeRawUnsafe'>;

/**
 * Content snapshots: taking them (by hand, automatically before staff edit, and nightly), keeping a sensible number,
 * comparing one with the app as it is now, and putting one back. See content-tables.ts for what is in them.
 */
@Injectable()
export class SnapshotService implements OnModuleInit, OnModuleDestroy {
  private readonly logger = new Logger(SnapshotService.name);
  private timer: NodeJS.Timeout | null = null;
  private restoring = false;
  private lastAutoCheck = 0;
  private autoRun: Promise<void> | null = null;
  private nightlySkippedOn = '';

  constructor(private readonly prisma: PrismaService) {}

  onModuleInit() {
    if (process.env.CONTENT_SNAPSHOT_TIMER === 'off') return;
    const run = () => this.tick().catch((e) => this.logger.error(`nightly content snapshot failed: ${e?.message ?? e}`));
    setTimeout(run, 60_000).unref?.();
    this.timer = setInterval(run, TICK_MS);
    this.timer.unref?.();
  }
  onModuleDestroy() {
    if (this.timer) clearInterval(this.timer);
  }

  get isRestoring() {
    return this.restoring;
  }

  /** Every content table's rows, read in one consistent view, plus the newest migration. */
  async capture(): Promise<{ tables: Tables; schema: string | null }> {
    return this.prisma.$transaction(
      async (tx) => {
        const existing = new Set(
          (await tx.$queryRawUnsafe<{ name: string }[]>(
            `select table_name as name from information_schema.tables where table_schema = current_schema()`,
          )).map((r) => r.name),
        );
        const tables: Tables = {};
        for (const t of CONTENT_TABLES) {
          if (!existing.has(t.name)) continue;
          const [row] = await tx.$queryRawUnsafe<{ j: string }[]>(
            `select coalesce(json_agg(x order by x.${ident(t.pk)}), '[]'::json)::text as j from ${ident(t.name)} x`,
          );
          tables[t.name] = JSON.parse(row.j);
        }
        let schema: string | null = null;
        if (existing.has('_prisma_migrations')) {
          const [m] = await tx.$queryRawUnsafe<{ name: string }[]>(
            `select migration_name as name from "_prisma_migrations" where finished_at is not null and rolled_back_at is null order by migration_name desc limit 1`,
          );
          schema = m?.name ?? null;
        }
        return { tables, schema };
      },
      { isolationLevel: 'RepeatableRead' as any, timeout: 60_000 },
    );
  }

  /** Takes a snapshot. With `dedupe`, nothing is stored when the content is the same as the newest snapshot. */
  async take(kind: SnapshotKind, opts: { label?: string | null; by?: string | null; dedupe?: boolean } = {}) {
    const { tables, schema } = await this.capture();
    const hash = hashTables(tables);
    if (opts.dedupe) {
      const newest = await this.prisma.contentSnapshot.findFirst({ orderBy: [{ createdAt: 'desc' }, { id: 'desc' }], select: { id: true, hash: true } });
      if (newest?.hash === hash) return { skipped: true as const, id: newest.id };
    }
    const file: SnapshotFile = { format: SNAPSHOT_FORMAT, version: 1, takenAt: new Date().toISOString(), schema, tables };
    return this.store(kind, file, hash, opts.label ?? null, opts.by ?? null);
  }

  private async store(kind: SnapshotKind, file: SnapshotFile, hash: string, label: string | null, by: string | null) {
    const data = encodeSnapshot(file);
    const row = await this.prisma.contentSnapshot.create({
      data: { kind, label, createdBy: by, hash, size: data.length, counts: countsOf(file.tables), schema: file.schema, data: new Uint8Array(data) },
      select: LISTED,
    });
    return { skipped: false as const, ...row };
  }

  /** Keeps a snapshot read from a downloaded file, so it can be compared and restored like any other. */
  async importFile(raw: unknown, by: string | null) {
    const file = decodeSnapshot(Buffer.from(typeof raw === 'string' ? raw : JSON.stringify(raw), 'utf8'));
    const known = new Set(CONTENT_TABLES.map((t) => t.name));
    const tables: Tables = {};
    for (const [name, rows] of Object.entries(file.tables)) if (known.has(name)) tables[name] = rows;
    const clean: SnapshotFile = { ...file, tables };
    const when = Number.isNaN(Date.parse(file.takenAt)) ? '' : ` taken ${new Date(file.takenAt).toISOString().slice(0, 16).replace('T', ' ')} UTC`;
    return this.store('manual', clean, hashTables(tables), `Uploaded from a file${when}`, by);
  }

  list() {
    return this.prisma.contentSnapshot.findMany({ orderBy: { createdAt: 'desc' }, select: LISTED });
  }

  async file(id: string): Promise<{ row: { id: string; kind: string; label: string | null; createdAt: Date }; file: SnapshotFile }> {
    const row = await this.prisma.contentSnapshot.findUnique({ where: { id } });
    if (!row) throw new NotFoundException('That snapshot no longer exists.');
    return { row, file: decodeSnapshot(row.data) };
  }

  /** A snapshot, with what restoring it would change now. */
  async detail(id: string) {
    const { file } = await this.file(id);
    const row = await this.prisma.contentSnapshot.findUnique({ where: { id }, select: LISTED });
    const now = await this.capture();
    const media = mediaIdsIn(file.tables);
    const found = media.length
      ? await this.prisma.mediaFile.findMany({ where: { id: { in: media } }, select: { id: true } })
      : [];
    return {
      ...row,
      changes: diffTables(file.tables, now.tables),
      tables: CONTENT_TABLES.filter((t) => file.tables[t.name]).map((t) => ({ table: t.name, label: t.label, rows: file.tables[t.name].length })),
      missingPictures: media.length - found.length,
      sameSchema: !file.schema || !now.schema || file.schema === now.schema,
    };
  }

  async remove(id: string) {
    const gone = await this.prisma.contentSnapshot.deleteMany({ where: { id } });
    if (!gone.count) throw new NotFoundException('That snapshot no longer exists.');
  }

  /** Before staff change anything: a snapshot of how things were, unless one was taken in the last 15 minutes. */
  async beforeEdit(by: string | null): Promise<void> {
    if (this.restoring) return;
    const now = Date.now();
    if (this.autoRun) return this.autoRun;
    if (now - this.lastAutoCheck < AUTO_GAP_MS) return;
    this.lastAutoCheck = now;
    this.autoRun = (async () => {
      const newest = await this.prisma.contentSnapshot.findFirst({ orderBy: { createdAt: 'desc' }, select: { createdAt: true } });
      if (newest && now - newest.createdAt.getTime() < AUTO_GAP_MS) return;
      await this.take('auto', { by, dedupe: true });
      await this.prune();
    })().finally(() => {
      this.autoRun = null;
    });
    return this.autoRun;
  }

  /** Every half hour: the nightly snapshot once 02:00 UK time has passed, and tidying old automatic ones. */
  async tick() {
    if (this.restoring) return;
    const today = ukTodayStr();
    if (this.nightlySkippedOn === today) return;
    const last = await this.prisma.contentSnapshot.findFirst({ where: { kind: 'nightly' }, orderBy: { createdAt: 'desc' }, select: { createdAt: true } });
    if (!nightlyDue(last?.createdAt ?? null)) return;
    const r = await this.take('nightly', { dedupe: true });
    if (r.skipped) this.nightlySkippedOn = today; // nothing changed since the newest snapshot: that one already covers tonight
    await this.prune();
  }

  async prune(now: Date = new Date()) {
    const all = await this.prisma.contentSnapshot.findMany({ select: { id: true, kind: true, createdAt: true } });
    const ids = toPrune(all, now);
    if (ids.length) await this.prisma.contentSnapshot.deleteMany({ where: { id: { in: ids } } });
    return ids.length;
  }

  /**
   * Puts a snapshot's content back. A safety snapshot of the content as it is now is taken first, so the restore can be
   * undone by restoring that one. Everything happens in one transaction: if any part fails, nothing changes.
   */
  async restore(id: string, by: string | null): Promise<RestoreResult> {
    if (this.restoring) throw new ConflictException('A restore is already running.');
    this.restoring = true;
    try {
      const { row, file } = await this.file(id);
      const when = row.createdAt.toLocaleString('en-GB', { timeZone: 'Europe/London', dateStyle: 'medium', timeStyle: 'short' });
      const safety = await this.take('before-restore', { label: `Before restoring the snapshot of ${when}`, by });
      const current = await this.prisma.$queryRawUnsafe<{ name: string }[]>(
        `select migration_name as name from "_prisma_migrations" where finished_at is not null and rolled_back_at is null order by migration_name desc limit 1`,
      ).catch(() => []);
      const out = await this.prisma.$transaction((tx) => applyTables(tx, file.tables), { timeout: 120_000, maxWait: 15_000 });
      const warnings = [...out.warnings];
      if (file.schema && current[0]?.name && file.schema !== current[0].name) {
        warnings.push('The snapshot was taken before a later app update. Anything that update added keeps its current value.');
      }
      const media = mediaIdsIn(file.tables);
      if (media.length) {
        const found = await this.prisma.mediaFile.count({ where: { id: { in: media } } });
        if (found < media.length) warnings.push(`${media.length - found} picture(s) in the snapshot are no longer stored and will not show.`);
      }
      this.lastAutoCheck = Date.now(); // the safety copy covers the next edits
      return { restoredFrom: row.id, safetySnapshotId: safety.id, restored: out.restored, hidden: out.hidden, warnings };
    } finally {
      this.restoring = false;
    }
  }
}

async function columnsOf(tx: Tx, table: string): Promise<Set<string>> {
  const rows = await tx.$queryRawUnsafe<{ name: string }[]>(
    `select column_name as name from information_schema.columns where table_schema = current_schema() and table_name = $1`,
    table,
  );
  return new Set(rows.map((r) => r.name));
}

/**
 * Writes the snapshot's tables over the current content, inside the caller's transaction. Tables the snapshot does not
 * have, or the database no longer has, are left alone. Exported for the database tests.
 */
export async function applyTables(tx: Tx, tables: Tables) {
  const plan: { t: ContentTable; rows: Record<string, unknown>[]; cols: Set<string> }[] = [];
  const warnings: string[] = [];
  for (const t of CONTENT_TABLES) {
    const rows = tables[t.name];
    if (!rows) continue;
    const cols = await columnsOf(tx, t.name);
    if (!cols.size) {
      warnings.push(`${t.label} are not in this version of the app, so they were skipped.`);
      continue;
    }
    plan.push({ t, rows, cols });
  }

  // Nobody else changes content while it is being rewritten.
  if (plan.length) await tx.$executeRawUnsafe(`lock table ${plan.map((p) => ident(p.t.name)).join(', ')} in share row exclusive mode`);

  // 1. Unique columns of the merged tables out of the way, so rows can swap slugs and pins.
  for (const { t, cols } of plan) {
    const sets = (t.uniques ?? []).filter((u) => cols.has(u.column)).map((u) =>
      u.nullable
        ? `${ident(u.column)} = null`
        // once is enough: a row hidden by an earlier restore already carries its key
        : `${ident(u.column)} = case when ${ident(u.column)} like '%~' || ${ident(t.pk)} then ${ident(u.column)} else ${ident(u.column)} || '~' || ${ident(t.pk)} end`,
    );
    if (t.mode === 'merge' && sets.length) await tx.$executeRawUnsafe(`update ${ident(t.name)} set ${sets.join(', ')}`);
  }

  // 2. Rows that are not in the snapshot go, children before parents. Merged tables keep (hidden) what guests still use.
  const hidden: { table: string; label: string; name: string }[] = [];
  for (const { t, rows } of [...plan].reverse()) {
    if (t.mode === 'replace') {
      await tx.$executeRawUnsafe(`delete from ${ident(t.name)}`);
      continue;
    }
    const keep = JSON.stringify(rows.map((r) => String(r[t.pk])));
    const notInSnapshot = `${ident(t.pk)} not in (select jsonb_array_elements_text($1::jsonb))`;
    const used = (t.guestRefs ?? [])
      .map((g) => `exists (select 1 from ${ident(g.table)} g where g.${ident(g.column)} = x.${ident(t.pk)})`)
      .join(' or ');
    if (used && t.hide) {
      const kept = await tx.$queryRawUnsafe<Record<string, unknown>[]>(
        `select * from ${ident(t.name)} x where x.${notInSnapshot} and (${used})`,
        keep,
      );
      if (kept.length) {
        await tx.$executeRawUnsafe(
          `update ${ident(t.name)} x set ${ident(t.hide.column)} = ${t.hide.value ? 'true' : 'false'} where x.${notInSnapshot} and (${used})`,
          keep,
        );
        for (const r of kept) hidden.push({ table: t.name, label: t.label, name: rowTitle(t, r).replace(/~[^~]*$/, '') });
      }
      await tx.$executeRawUnsafe(`delete from ${ident(t.name)} x where x.${notInSnapshot} and not (${used})`, keep);
    } else {
      await tx.$executeRawUnsafe(`delete from ${ident(t.name)} x where x.${notInSnapshot}`, keep);
    }
  }

  // 3. The snapshot's rows back in, parents before children.
  const restored: Record<string, number> = {};
  for (const { t, rows, cols } of plan) {
    restored[t.name] = rows.length;
    if (!rows.length) continue;
    const present = new Set<string>();
    for (const r of rows) for (const k of Object.keys(r)) if (cols.has(k)) present.add(k);
    if (!present.has(t.pk)) throw new Error(`The snapshot's ${t.label} have no keys.`);
    const list = [...present].map(ident).join(', ');
    let sql = `insert into ${ident(t.name)} (${list}) select ${list} from json_populate_recordset(null::${ident(t.name)}, $1::json)`;
    if (t.mode === 'merge') {
      const updates = [...present].filter((c) => c !== t.pk).map((c) => `${ident(c)} = excluded.${ident(c)}`);
      sql += updates.length ? ` on conflict (${ident(t.pk)}) do update set ${updates.join(', ')}` : ` on conflict (${ident(t.pk)}) do nothing`;
    }
    await tx.$executeRawUnsafe(sql, JSON.stringify(rows));
  }
  return { restored, hidden, warnings };
}
