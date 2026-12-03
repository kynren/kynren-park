import { BadRequestException, Injectable, NotFoundException } from '@nestjs/common';
import { PrismaService } from '../prisma/prisma.service.js';
import { ukTodayStr } from '../common/uk-date.js';

const STATUSES = ['SCHEDULED', 'DELAYED', 'FULL', 'CANCELLED', 'FINISHED'];
const TIME = /^([01]\d|2[0-3]):[0-5]\d$/;

export interface Times {
  start: string;
  end: string;
  status: string;
}
export interface Slot extends Times {
  attractionId: string;
}

/** A show's times from a form: "HH:MM", ending after it starts. */
export function cleanTimes(b: { start?: unknown; end?: unknown; status?: unknown }): Times {
  const start = String(b.start ?? '');
  const end = String(b.end ?? '');
  if (!TIME.test(start) || !TIME.test(end)) throw new BadRequestException('start and end must be HH:MM');
  if (end <= start) throw new BadRequestException('The show must end after it starts.');
  const status = b.status === undefined || b.status === null || b.status === '' ? 'SCHEDULED' : String(b.status);
  if (!STATUSES.includes(status)) throw new BadRequestException('That status is not known.');
  return { start, end, status };
}

/** Days of the week (0 = Sunday), each once; refuses an empty or unknown choice. */
export function cleanDays(v: unknown): number[] {
  const days = [...new Set((Array.isArray(v) ? v : []).map(Number))].filter((d) => Number.isInteger(d) && d >= 0 && d <= 6);
  if (days.length === 0) throw new BadRequestException('Select at least one day of the week');
  return days;
}

export function dateOnly(v: unknown): Date {
  const s = String(v ?? '');
  const d = new Date(`${s}T00:00:00.000Z`);
  if (!/^\d{4}-\d{2}-\d{2}$/.test(s) || Number.isNaN(d.getTime()) || d.toISOString().slice(0, 10) !== s) {
    throw new BadRequestException('date must be YYYY-MM-DD');
  }
  return d;
}

const ymd = (d: Date) => d.toISOString().slice(0, 10);
const at = (date: string, hhmm: string) => new Date(`${date}T${hhmm}:00.000Z`);
const key = (s: { attractionId: string; start: string }) => `${s.attractionId} ${s.start}`;

/** One of each show per start time, the one added last winning. */
export function withoutRepeats<T extends { attractionId: string; start: string }>(rows: T[]): T[] {
  return [...new Map(rows.map((r) => [key(r), r])).values()];
}

/**
 * The programme: the weekly pattern (by day of the week) and special days (a date with its own shows). A show appears
 * once per start time on a day: adding it again updates the line that is there.
 */
@Injectable()
export class ProgrammeService {
  constructor(private readonly prisma: PrismaService) {}

  // ---- weekly -----------------------------------------------------------------

  /** Puts a show at these times on a day of the week: the line already there is updated (and any repeat removed). */
  private async put(dayOfWeek: number, attractionId: string, oldStart: string, t: Times): Promise<'created' | 'updated'> {
    const rows = await this.prisma.weeklySession.findMany({
      where: { dayOfWeek, attractionId, start: { in: [oldStart, t.start] } },
      orderBy: [{ createdAt: 'asc' }, { id: 'asc' }],
    });
    const keep = rows.filter((r) => r.start === oldStart).pop() ?? rows.pop();
    if (!keep) {
      await this.prisma.weeklySession.create({ data: { dayOfWeek, attractionId, start: t.start, end: t.end, status: t.status as any } });
      return 'created';
    }
    const others = rows.filter((r) => r.id !== keep.id).map((r) => r.id);
    if (others.length) await this.prisma.weeklySession.deleteMany({ where: { id: { in: others } } });
    await this.prisma.weeklySession.update({ where: { id: keep.id }, data: { start: t.start, end: t.end, status: t.status as any } });
    if (keep.start !== t.start || keep.end !== t.end) await this.followWeekly(dayOfWeek, attractionId, keep.start, t);
    return 'updated';
  }

  private async drop(dayOfWeek: number, attractionId: string, start: string): Promise<number> {
    const r = await this.prisma.weeklySession.deleteMany({ where: { dayOfWeek, attractionId, start } });
    if (r.count) await this.followWeekly(dayOfWeek, attractionId, start, null);
    return r.count;
  }

  async addWeekly(b: any) {
    if (!b?.attractionId) throw new BadRequestException('attractionId, start and end are required');
    const t = cleanTimes(b);
    const days = cleanDays(Array.isArray(b.days) && b.days.length ? b.days : [b.dayOfWeek]);
    const done = { created: 0, updated: 0 };
    for (const day of days) done[await this.put(day, String(b.attractionId), t.start, t)]++;
    return done;
  }

  /**
   * Changes one weekly show time. With `days`, exactly those days of the week have it afterwards: ticked days get the
   * new times, and unticked days that had it at the old start lose it.
   */
  async editWeekly(id: string, b: any) {
    const row = await this.prisma.weeklySession.findUnique({ where: { id } });
    if (!row) throw new NotFoundException('That show time no longer exists.');
    const t = cleanTimes({ start: b.start ?? row.start, end: b.end ?? row.end, status: b.status ?? row.status });
    const days = b.days === undefined ? [b.dayOfWeek === undefined ? row.dayOfWeek : Number(b.dayOfWeek)] : cleanDays(b.days);
    const had = await this.prisma.weeklySession.findMany({ where: { attractionId: row.attractionId, start: row.start }, select: { dayOfWeek: true } });
    const leaving = b.days === undefined
      ? (days[0] !== row.dayOfWeek ? [row.dayOfWeek] : [])
      : [...new Set(had.map((h) => h.dayOfWeek))].filter((d) => !days.includes(d));
    const done = { created: 0, updated: 0, removed: 0 };
    for (const day of days) done[await this.put(day, row.attractionId, row.start, t)]++;
    for (const day of leaving) done.removed += await this.drop(day, row.attractionId, row.start);
    return done;
  }

  async removeWeekly(id: string) {
    const row = await this.prisma.weeklySession.findUnique({ where: { id } });
    if (!row) return { deleted: false };
    await this.prisma.weeklySession.delete({ where: { id } });
    const twin = await this.prisma.weeklySession.count({ where: { dayOfWeek: row.dayOfWeek, attractionId: row.attractionId, start: row.start } });
    if (!twin) await this.followWeekly(row.dayOfWeek, row.attractionId, row.start, null);
    return { deleted: true };
  }

  /** Gives other days of the week exactly the programme of one day (without its repeats). */
  async copyDay(b: any) {
    const from = cleanDays([b?.from])[0];
    const to = cleanDays(b?.to).filter((d) => d !== from);
    if (to.length === 0) throw new BadRequestException('Choose at least one other day to copy to.');
    const order = [{ createdAt: 'asc' as const }, { id: 'asc' as const }];
    const source = withoutRepeats(await this.prisma.weeklySession.findMany({ where: { dayOfWeek: from }, orderBy: order }));
    if (source.length === 0) throw new BadRequestException('That day has no shows to copy.');
    const wanted = new Set(source.map(key));
    const done = { days: to.length, created: 0, updated: 0, removed: 0 };
    for (const day of to) {
      const there = await this.prisma.weeklySession.findMany({ where: { dayOfWeek: day }, orderBy: order });
      for (const gone of withoutRepeats(there.filter((r) => !wanted.has(key(r))))) done.removed += await this.drop(day, gone.attractionId, gone.start);
      for (const s of source) done[await this.put(day, s.attractionId, s.start, s)]++;
    }
    return done;
  }

  /** Removes lines that repeat a show at the same start time on a day, keeping the one added last. */
  async removeRepeats(b: any) {
    const where = b?.day === undefined || b?.day === null ? {} : { dayOfWeek: cleanDays([b.day])[0] };
    const rows = await this.prisma.weeklySession.findMany({ where, orderBy: [{ createdAt: 'asc' }, { id: 'asc' }] });
    const keep = new Set([...new Map(rows.map((r) => [`${r.dayOfWeek} ${key(r)}`, r.id])).values()]);
    const extra = rows.filter((r) => !keep.has(r.id)).map((r) => r.id);
    if (extra.length) await this.prisma.weeklySession.deleteMany({ where: { id: { in: extra } } });
    return { removed: extra.length };
  }

  // ---- special days -------------------------------------------------------------

  async specialDays() {
    const days = await this.prisma.specialDay.findMany({ orderBy: { date: 'asc' }, include: { _count: { select: { slots: true } } } });
    return days.map((d) => ({ date: ymd(d.date), label: d.label, shows: d._count.slots }));
  }

  async specialDay(date: string) {
    const d = await this.prisma.specialDay.findUnique({
      where: { date: dateOnly(date) },
      include: { slots: { orderBy: [{ start: 'asc' }], include: { attraction: { select: { id: true, name: true, category: true } } } } },
    });
    return d ? { date, special: true, label: d.label, slots: d.slots } : { date, special: false, label: null, slots: [] };
  }

  /** Gives a date its own programme, starting from that weekday's usual shows or from nothing. */
  async makeSpecial(b: any) {
    const date = dateOnly(b?.date);
    if (await this.prisma.specialDay.findUnique({ where: { date } })) throw new BadRequestException('That date already has its own programme.');
    const weekly = b?.from === 'empty'
      ? []
      : withoutRepeats(await this.prisma.weeklySession.findMany({ where: { dayOfWeek: date.getUTCDay() }, orderBy: [{ createdAt: 'asc' }, { id: 'asc' }] }));
    const label = String(b?.label ?? '').trim().slice(0, 60) || null;
    await this.prisma.specialDay.create({
      data: { date, label, slots: { create: weekly.map((w) => ({ attractionId: w.attractionId, start: w.start, end: w.end, status: w.status })) } },
    });
    return this.specialDay(ymd(date));
  }

  async addSlot(date: string, b: any) {
    const day = dateOnly(date);
    if (!(await this.prisma.specialDay.findUnique({ where: { date: day } }))) throw new NotFoundException('That date does not have its own programme.');
    if (!b?.attractionId) throw new BadRequestException('Pick a show.');
    const t = cleanTimes(b);
    const attractionId = String(b.attractionId);
    await this.prisma.daySlot.upsert({
      where: { date_attractionId_start: { date: day, attractionId, start: t.start } },
      create: { date: day, attractionId, start: t.start, end: t.end, status: t.status as any },
      update: { end: t.end, status: t.status as any },
    });
    return this.specialDay(date);
  }

  async editSlot(id: string, b: any) {
    const slot = await this.prisma.daySlot.findUnique({ where: { id } });
    if (!slot) throw new NotFoundException('That show time no longer exists.');
    const t = cleanTimes({ start: b.start ?? slot.start, end: b.end ?? slot.end, status: b.status ?? slot.status });
    // moving onto a time the show already has: one line remains
    await this.prisma.daySlot.deleteMany({ where: { date: slot.date, attractionId: slot.attractionId, start: t.start, id: { not: id } } });
    await this.prisma.daySlot.update({ where: { id }, data: { start: t.start, end: t.end, status: t.status as any } });
    if (t.start !== slot.start || t.end !== slot.end) await this.follow([ymd(slot.date)], slot.attractionId, slot.start, t);
    return this.specialDay(ymd(slot.date));
  }

  async removeSlot(id: string) {
    const slot = await this.prisma.daySlot.findUnique({ where: { id } });
    if (!slot) return { deleted: false };
    await this.prisma.daySlot.delete({ where: { id } });
    await this.follow([ymd(slot.date)], slot.attractionId, slot.start, null);
    return { deleted: true };
  }

  /** Back to the weekly programme: the date's own shows go, with any live changes made to times the week does not have. */
  async removeSpecial(date: string) {
    const day = dateOnly(date);
    const special = await this.prisma.specialDay.findUnique({ where: { date: day }, include: { slots: true } });
    if (!special) return { deleted: false };
    const weekly = new Set((await this.prisma.weeklySession.findMany({ where: { dayOfWeek: day.getUTCDay() } })).map(key));
    for (const s of special.slots) if (!weekly.has(key(s))) await this.follow([date], s.attractionId, s.start, null);
    await this.prisma.specialDay.delete({ where: { date: day } });
    return { deleted: true };
  }

  // ---- keeping dated rows in step ----------------------------------------------

  /**
   * A date only gets a row of its own once something happens on it (a delay, a guest planning it). When the weekly show
   * it came from moves or goes, those rows from today on must follow, or the date would show the old time as well.
   */
  private async followWeekly(dayOfWeek: number, attractionId: string, oldStart: string, to: Times | null) {
    const today = ukTodayStr();
    const rows = await this.prisma.showSession.findMany({ where: { attractionId, date: { gte: dateOnly(today) } }, select: { date: true } });
    const special = new Set((await this.prisma.specialDay.findMany({ where: { date: { gte: dateOnly(today) } } })).map((d) => ymd(d.date)));
    const dates = [...new Set(rows.map((r) => ymd(r.date)))].filter((d) => dateOnly(d).getUTCDay() === dayOfWeek && !special.has(d));
    await this.follow(dates, attractionId, oldStart, to);
  }

  private async follow(dates: string[], attractionId: string, oldStart: string, to: Times | null) {
    for (const date of dates) {
      const old = await this.prisma.showSession.findFirst({ where: { attractionId, startTime: at(date, oldStart) } });
      if (!old) continue;
      const taken = to && to.start !== oldStart ? await this.prisma.showSession.findFirst({ where: { attractionId, startTime: at(date, to.start) } }) : null;
      if (!to || taken) await this.prisma.showSession.delete({ where: { id: old.id } });
      else await this.prisma.showSession.update({ where: { id: old.id }, data: { startTime: at(date, to.start), endTime: at(date, to.end) } });
    }
  }
}
