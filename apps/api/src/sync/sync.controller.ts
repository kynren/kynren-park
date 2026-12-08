import { Controller, Get, Query, Req, Res } from '@nestjs/common';
import { ApiTags } from '@nestjs/swagger';
import { createHash } from 'node:crypto';
import type { Request, Response } from 'express';
import { PrismaService } from '../prisma/prisma.service.js';
import { Public } from '../common/decorators.js';
import { resolveHomeScreen } from '../admin/home-screen.util.js';
import { ScheduleService } from '../schedule/schedule.service.js';
import { GuestService } from '../guest/guest.service.js';

function todayStr() {
  return new Date().toISOString().slice(0, 10);
}

@ApiTags('sync')
@Controller('sync')
export class SyncController {
  constructor(
    private readonly prisma: PrismaService,
    private readonly schedule: ScheduleService,
    private readonly guest: GuestService,
  ) {}

  /**
   * Everything the mobile app needs to work fully offline for a given date.
   * The client persists this and re-fetches with If-None-Match to get a cheap
   * 304 when nothing has changed.
   */
  @Public()
  @Get('bundle')
  async bundle(@Query('date') date: string | undefined, @Req() req: Request, @Res() res: Response) {
    const day = date && /^\d{4}-\d{2}-\d{2}$/.test(date) ? date : todayStr();
    const start = new Date(`${day}T00:00:00.000Z`);
    const end = new Date(`${day}T23:59:59.999Z`);

    const [attractions, pois, walkEdges, restaurants, shops, ticketTypes, content, announcements, sessions, mapConfig, defaultMap, branding, walkthroughConfig, walkthroughSteps, facilityCategories] =
      await Promise.all([
        this.prisma.attraction.findMany({ where: { active: true }, orderBy: { sortOrder: 'asc' } }),
        this.prisma.pointOfInterest.findMany(),
        this.prisma.walkEdge.findMany(),
        this.prisma.restaurant.findMany({
          where: { active: true },
          // the order they were added; without one the database moves a restaurant about each time it is edited
          orderBy: [{ createdAt: 'asc' }, { id: 'asc' }],
          include: { menuItems: { where: { available: true } } },
        }),
        this.prisma.shop.findMany({
          where: { active: true },
          orderBy: { name: 'asc' },
          include: { items: { where: { available: true }, orderBy: [{ sortOrder: 'asc' }, { name: 'asc' }] } },
        }),
        this.prisma.ticketType.findMany({ where: { onSale: true } }),
        this.prisma.contentPage.findMany({ where: { published: true }, orderBy: { sortOrder: 'asc' } }),
        this.prisma.announcement.findMany({
          where: { OR: [{ audience: 'ALL' }, { targetDate: start }] },
          orderBy: { createdAt: 'desc' },
          take: 20,
        }),
        // The programme is defined weekly (by day of the week), materialised for
        // this date and merged with any live overrides (delays/cancellations) —
        // the same logic the admin's Live Schedule Board and Shows page use, so
        // a staff change actually reaches guests instead of only the dashboard.
        this.schedule.byDate(day),
        this.prisma.mapConfig.findFirst(),
        this.prisma.parkMap.findFirst({ where: { isDefault: true } }),
        this.prisma.branding.findFirst(),
        this.prisma.walkthroughConfig.findFirst(),
        this.prisma.walkthroughStep.findMany({ where: { active: true }, orderBy: [{ screen: 'asc' }, { order: 'asc' }] }),
        // the kinds of facility pin: the app draws, names and filters facility pins by these
        this.prisma.facilityCategory.findMany({ orderBy: [{ sortOrder: 'asc' }, { label: 'asc' }], select: { key: true, label: true, emoji: true, color: true, visible: true, sortOrder: true } }),
      ]);
    // The global on/off switch overrides every step's own `active` flag —
    // disabled means the app sees no steps at all, no mobile-side change needed.
    const walkthrough = (walkthroughConfig?.enabled ?? true) ? walkthroughSteps : [];

    // The next date after today that actually has shows in the weekly
    // programme — used by the app's "programme available from" message instead
    // of a fixed season date. Respects the season opening if one is set.
    const programWeekdays = new Set(
      (await this.prisma.weeklySession.findMany({ select: { dayOfWeek: true }, distinct: ['dayOfWeek'] })).map((r) => r.dayOfWeek),
    );
    // special days override their weekday: one with shows counts, one without is a day off
    const specials = new Map(
      (await this.prisma.specialDay.findMany({ where: { date: { gt: start } }, include: { _count: { select: { slots: true } } } })).map((d) => [d.date.toISOString().slice(0, 10), d._count.slots > 0]),
    );
    let nextProgramDate: string | null = null;
    if (programWeekdays.size > 0 || [...specials.values()].some(Boolean)) {
      const cursor = new Date(`${day}T00:00:00.000Z`);
      cursor.setUTCDate(cursor.getUTCDate() + 1); // always a later day, never today
      const seasonOpens = branding?.seasonOpens && /^\d{4}-\d{2}-\d{2}$/.test(branding.seasonOpens) ? new Date(`${branding.seasonOpens}T00:00:00.000Z`) : null;
      if (seasonOpens && cursor < seasonOpens) cursor.setTime(seasonOpens.getTime());
      for (let i = 0; i < 366; i++) {
        const ymd = cursor.toISOString().slice(0, 10);
        if (specials.get(ymd) ?? programWeekdays.has(cursor.getUTCDay())) { nextProgramDate = ymd; break; }
        cursor.setUTCDate(cursor.getUTCDate() + 1);
      }
    }

    // The live, admin-designed home screen (published default), or null → the
    // app falls back to its built-in home look.
    const home = await resolveHomeScreen(this.prisma);

    // Admin-managed decorative images, keyed by slot for <ManagedImage>.
    const images = Object.fromEntries(
      (await this.prisma.managedImage.findMany()).map((r) => [
        r.key,
        { imageUrl: r.imageUrl, imageUrlDark: r.imageUrlDark, fit: r.fit, position: r.position, fade: r.fade, animation: r.animation },
      ]),
    );

    // The help line and the passport (its stamps carry only a hash of their codes).
    const { guest, passport } = await this.guest.forBundle();

    const payload = {
      date: day,
      attractions,
      pois,
      facilityCategories,
      walkEdges,
      restaurants,
      shops,
      ticketTypes,
      content,
      announcements,
      sessions,
      nextProgramDate,
      walkthrough,
      mapConfig,
      defaultMap,
      branding,
      home,
      images,
      guest,
      passport,
    };

    // The tag is taken from the content alone: with the time it was made in it, every request looked changed and the
    // cheap "nothing new" answer (304) never happened.
    const etag = `"${createHash('sha1').update(JSON.stringify(payload)).digest('hex')}"`;
    const body = JSON.stringify({ ...payload, generatedAt: new Date().toISOString() });

    if (req.headers['if-none-match'] === etag) {
      res.status(304).end();
      return;
    }
    res.setHeader('ETag', etag);
    res.setHeader('Cache-Control', 'no-cache');
    res.type('application/json').send(body);
  }
}
