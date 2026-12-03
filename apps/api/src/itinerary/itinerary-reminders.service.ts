import { Injectable, Logger, OnModuleInit, OnModuleDestroy } from '@nestjs/common';
import { PrismaService } from '../prisma/prisma.service.js';
import { PushService } from '../notifications/push.service.js';
import { parseGeoCalibration, walkMinutes } from '@kynren/shared';
import {
  freshPosition, headingHomeDue, headingHomeText, nextShuttle, reminderDue, reminderText, showEnd,
} from './leave-time.js';

// Show/session times (including revisedStart) are stored as the admin's UK
// wall-clock digits wearing a UTC label, not real UTC — see
// apps/mobile/lib/format.ts and schedule.service.ts's ukTodayStr() for the
// full rationale. "Now" has to be computed the same way so a plain epoch
// subtraction against a session's startTime yields real UK minutes-until-start.
function ukNow(): Date {
  const parts = new Intl.DateTimeFormat('en-GB', {
    timeZone: 'Europe/London',
    year: 'numeric', month: '2-digit', day: '2-digit',
    hour: '2-digit', minute: '2-digit', second: '2-digit',
    hourCycle: 'h23',
  }).formatToParts(new Date());
  const get = (t: string) => parts.find((p) => p.type === t)!.value;
  return new Date(`${get('year')}-${get('month')}-${get('day')}T${get('hour')}:${get('minute')}:${get('second')}.000Z`);
}
function ukTodayStr(): string {
  return ukNow().toISOString().slice(0, 10);
}

const TICK_MS = 60_000;

/**
 * Fires the "Vikings starts in 20 minutes" push for each saved itinerary
 * item, per ItineraryItem.reminderMins — or, when the guest's position is
 * recent, in time to walk there ("about a 12-minute walk: leave by 19:43",
 * see leave-time.ts). After the evening show, a "heading home" push with the
 * next shuttle. Follows the same OnModuleInit
 * setInterval pattern as StatusService — deliberately no new cron/queue
 * dependency for a single once-a-minute sweep.
 */
@Injectable()
export class ItineraryRemindersService implements OnModuleInit, OnModuleDestroy {
  private readonly logger = new Logger(ItineraryRemindersService.name);
  private timer: NodeJS.Timeout | null = null;

  constructor(
    private readonly prisma: PrismaService,
    private readonly push: PushService,
  ) {}

  onModuleInit() {
    this.timer = setInterval(() => this.tick().catch((e) => this.logger.error(e)), TICK_MS);
  }
  onModuleDestroy() {
    if (this.timer) clearInterval(this.timer);
  }

  async tick() {
    await this.reminders();
    await this.headingHome();
  }

  private async calibration() {
    const map = await this.prisma.parkMap.findFirst({ where: { isDefault: true }, select: { geoCalibration: true } });
    return parseGeoCalibration(map?.geoCalibration ?? null);
  }

  async reminders() {
    const today = new Date(`${ukTodayStr()}T00:00:00.000Z`);
    const now = ukNow();
    const realNow = new Date();

    const items = await this.prisma.itineraryItem.findMany({
      where: { reminderSentAt: null, showSession: { date: today } },
      include: {
        itinerary: { select: { userId: true, user: { select: { lastLat: true, lastLng: true, lastSeenAt: true } } } },
        showSession: { include: { attraction: { select: { name: true, slug: true, poi: { select: { lat: true, lng: true } }, insidePoi: { select: { lat: true, lng: true } } } } } },
      },
    });
    if (items.length === 0) return;
    const calibration = await this.calibration();

    const due: { it: (typeof items)[number]; walk: number | null }[] = [];
    for (const it of items) {
      const start = it.showSession.revisedStart ?? it.showSession.startTime;
      const minsUntil = (start.getTime() - now.getTime()) / 60_000;
      const u = it.itinerary.user;
      const here = freshPosition({ lat: u?.lastLat ?? null, lng: u?.lastLng ?? null, at: u?.lastSeenAt ?? null }, realNow);
      const poi = it.showSession.attraction.poi ?? it.showSession.attraction.insidePoi;
      const walk = here && poi ? walkMinutes(here, poi, calibration) : null;
      if (reminderDue(minsUntil, it.reminderMins, walk)) due.push({ it, walk });
    }
    if (due.length === 0) return;

    for (const { it, walk } of due) {
      // Still mark cancelled shows as handled below — just skip sending a
      // "starting soon" push for a show the guest already knows is off.
      if (it.showSession.status === 'CANCELLED') continue;
      const start = it.showSession.revisedStart ?? it.showSession.startTime;
      const text = reminderText(it.showSession.attraction.name, start, now, it.reminderMins, walk);
      const time = start.toISOString().slice(11, 16);
      await this.push.sendTemplatedToUsers(
        [it.itinerary.userId],
        'SHOW_REMINDER',
        { title: text.title, body: text.body, deepLink: `/attraction/${it.showSession.attraction.slug}` },
        { show: it.showSession.attraction.name, time, walk: text.walk, leaveBy: text.leaveBy },
        { type: 'reminder', showSessionId: it.showSessionId },
      ).catch((e) => this.logger.error(`Reminder push failed for item ${it.id}: ${(e as Error).message}`));
    }

    await this.prisma.itineraryItem.updateMany({
      where: { id: { in: due.map((d) => d.it.id) } },
      data: { reminderSentAt: new Date() },
    });
  }

  /** After the evening show: the next shuttle, and a pointer to the way back to the car. Once per guest per show. */
  async headingHome() {
    const today = new Date(`${ukTodayStr()}T00:00:00.000Z`);
    const now = ukNow();
    const items = await this.prisma.itineraryItem.findMany({
      where: { homeSentAt: null, showSession: { date: today, status: { not: 'CANCELLED' }, attraction: { category: 'EVENING_SHOW' } } },
      include: {
        itinerary: { select: { userId: true } },
        showSession: { include: { attraction: { select: { name: true } } } },
      },
    });
    const due = items.filter((it) => headingHomeDue(showEnd(it.showSession), now));
    if (due.length === 0) return;

    const routes = await this.prisma.shuttleRoute.findMany({ where: { active: true }, include: { stops: { orderBy: { order: 'asc' } } } });
    for (const it of due) {
      const end = showEnd(it.showSession).toISOString().slice(11, 16);
      const text = headingHomeText(it.showSession.attraction.name, nextShuttle(routes, end));
      await this.push.sendTemplatedToUsers(
        [it.itinerary.userId],
        'HEADING_HOME',
        { title: text.title, body: text.body, deepLink: '/' },
        { show: text.show, bus: text.bus },
        { type: 'reminder', showSessionId: it.showSessionId },
      ).catch((e) => this.logger.error(`Heading-home push failed for item ${it.id}: ${(e as Error).message}`));
    }
    await this.prisma.itineraryItem.updateMany({ where: { id: { in: due.map((d) => d.id) } }, data: { homeSentAt: new Date() } });
  }
}
