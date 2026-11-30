import { CallHandler, ExecutionContext, Injectable, Logger, NestInterceptor } from '@nestjs/common';
import type { Observable } from 'rxjs';
import { PrismaService } from '../prisma/prisma.service.js';
import { SnapshotService } from './snapshot.service.js';

const WRITES = new Set(['POST', 'PUT', 'PATCH', 'DELETE']);
/** Staff requests that never change park content. */
const SKIP = [/\/admin\/backups(\/|$)/, /\/auth\//];
/** An edit never waits longer than this for the snapshot. */
const WAIT_MS = 8_000;

/** Whether a request is a staff change that should first get an automatic snapshot. Pure, for the tests. */
export function wantsSnapshot(req: { method?: string; originalUrl?: string; url?: string; user?: { type?: string } }): boolean {
  if (!WRITES.has(String(req.method).toUpperCase()) || req.user?.type !== 'staff') return false;
  const path = String(req.originalUrl ?? req.url ?? '').split('?')[0];
  return !SKIP.some((re) => re.test(path));
}

/**
 * Before staff change anything, a snapshot of the content as it was (at most one every 15 minutes, and none when nothing
 * changed since the last one). A failed snapshot never blocks the edit.
 */
@Injectable()
export class AutoSnapshot implements NestInterceptor {
  private readonly logger = new Logger(AutoSnapshot.name);
  private names = new Map<string, string>();

  constructor(
    private readonly snapshots: SnapshotService,
    private readonly prisma: PrismaService,
  ) {}

  async intercept(ctx: ExecutionContext, next: CallHandler): Promise<Observable<unknown>> {
    const req = ctx.switchToHttp().getRequest();
    if (ctx.getType() === 'http' && wantsSnapshot(req)) {
      const work = this.nameOf(req.user?.sub).then((by) => this.snapshots.beforeEdit(by));
      const timeout = new Promise<void>((resolve) => setTimeout(resolve, WAIT_MS).unref?.());
      await Promise.race([work, timeout]).catch((e) => this.logger.warn(`automatic snapshot failed: ${e?.message ?? e}`));
      work.catch(() => undefined);
    }
    return next.handle();
  }

  private async nameOf(id?: string): Promise<string | null> {
    if (!id) return null;
    if (this.names.has(id)) return this.names.get(id)!;
    const staff = await this.prisma.staffUser.findUnique({ where: { id }, select: { name: true, email: true } }).catch(() => null);
    const name = staff?.name || staff?.email || null;
    if (name) this.names.set(id, name);
    return name;
  }
}
