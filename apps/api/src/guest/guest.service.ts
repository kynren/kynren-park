import { Injectable, Logger, OnModuleDestroy, OnModuleInit } from '@nestjs/common';
import { PrismaService } from '../prisma/prisma.service.js';
import { ukTodayStr } from '../common/uk-date.js';
import { GUEST_SETTINGS, settingsFromRows, stampHash, type GuestSettings } from './guest.logic.js';

const CLEANUP_MS = 6 * 60 * 60_000;

@Injectable()
export class GuestService implements OnModuleInit, OnModuleDestroy {
  private readonly logger = new Logger(GuestService.name);
  private timer: NodeJS.Timeout | null = null;

  constructor(private readonly prisma: PrismaService) {}

  onModuleInit() {
    const run = () => this.deleteOldGroups().catch((e) => this.logger.error(`group plan cleanup failed: ${e?.message ?? e}`));
    this.timer = setInterval(run, CLEANUP_MS);
    this.timer.unref?.();
  }
  onModuleDestroy() {
    if (this.timer) clearInterval(this.timer);
  }

  async settings(): Promise<GuestSettings> {
    const rows = await this.prisma.appSetting.findMany({ where: { key: { in: Object.values(GUEST_SETTINGS) } } });
    return settingsFromRows(rows);
  }

  async saveSettings(next: Partial<GuestSettings>): Promise<GuestSettings> {
    const ops = (Object.keys(next) as (keyof GuestSettings)[]).map((k) => {
      const key = GUEST_SETTINGS[k];
      const value = String(next[k]);
      return this.prisma.appSetting.upsert({ where: { key }, create: { key, value }, update: { value } });
    });
    await this.prisma.$transaction(ops);
    return this.settings();
  }

  /**
   * What the app gets: the help line and, when the passport is on, its stamps WITHOUT their codes (only a hash of each,
   * so a scanned poster can be checked offline but the codes cannot be read out of the app).
   */
  async forBundle() {
    const s = await this.settings();
    const stamps = s.passportEnabled
      ? await this.prisma.passportStamp.findMany({ where: { active: true }, orderBy: [{ sortOrder: 'asc' }, { name: 'asc' }] })
      : [];
    return {
      guest: { helpPhone: s.helpPhone || null, helpText: s.helpText || null },
      passport: s.passportEnabled && stamps.length
        ? {
            title: s.passportTitle,
            reward: s.passportReward || null,
            stamps: stamps.map((t) => ({ id: t.id, name: t.name, clue: t.clue, emoji: t.emoji, poiId: t.poiId, hash: stampHash(t.code) })),
          }
        : null,
    };
  }

  /** Group plans are deleted the day after their date. */
  async deleteOldGroups(today = ukTodayStr()) {
    const yesterday = new Date(Date.parse(`${today}T00:00:00Z`) - 86_400_000).toISOString().slice(0, 10);
    const { count } = await this.prisma.groupPlan.deleteMany({ where: { date: { lt: yesterday } } });
    return count;
  }
}
