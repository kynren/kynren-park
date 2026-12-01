import {
  BadRequestException, Body, Controller, Delete, Get, NotFoundException, Param, Patch, Post, Put, Query, UseGuards,
} from '@nestjs/common';
import { ApiBearerAuth, ApiTags } from '@nestjs/swagger';
import { Throttle } from '@nestjs/throttler';
import { PrismaService } from '../prisma/prisma.service.js';
import { Public, RequirePermission } from '../common/decorators.js';
import { PermissionsGuard } from '../common/guards.js';
import { ukTodayStr } from '../common/uk-date.js';
import { GuestService } from './guest.service.js';
import {
  cleanMeet, cleanRating, cleanSessionIds, cleanSettings, groupExpired, isDay, newGroupCode, newStampCode,
  normaliseGroupCode, stampLink, summarise,
} from './guest.logic.js';

const bad = (e: unknown) => new BadRequestException((e as Error)?.message || 'That was not accepted.');

function groupView(g: { code: string; name: string | null; date: string; sessionIds: string[]; meetLat: number | null; meetLng: number | null; meetNote: string | null; updatedAt: Date }) {
  return {
    code: g.code,
    name: g.name,
    date: g.date,
    sessionIds: g.sessionIds,
    meet: g.meetLat != null && g.meetLng != null ? { lat: g.meetLat, lng: g.meetLng, note: g.meetNote } : null,
    updatedAt: g.updatedAt.toISOString(),
  };
}

/** Group plans: a plan for the day, shared by a 6-character code. No account and no names. */
@ApiTags('groups')
@Controller('groups')
export class GroupsController {
  constructor(private readonly prisma: PrismaService) {}

  @Public()
  @Throttle({ default: { limit: 10, ttl: 60_000 } })
  @Post()
  async create(@Body() b: any) {
    if (!isDay(b?.date)) throw new BadRequestException('Which day is the plan for?');
    const name = typeof b?.name === 'string' && b.name.trim() ? b.name.trim().slice(0, 60) : null;
    let meet = { meetLat: null as number | null, meetLng: null as number | null, meetNote: null as string | null };
    try { if (b?.meet) meet = cleanMeet(b.meet); } catch (e) { throw bad(e); }
    for (let i = 0; i < 5; i++) {
      try {
        const g = await this.prisma.groupPlan.create({ data: { code: newGroupCode(), name, date: b.date, sessionIds: cleanSessionIds(b?.sessionIds), ...meet } });
        return groupView(g);
      } catch (e: any) {
        if (e?.code !== 'P2002') throw e; // a code already taken: try another
      }
    }
    throw new BadRequestException('Could not make a code. Try again.');
  }

  /** Reading by code; codes are tried at most 30 times a minute from one address. */
  @Public()
  @Throttle({ default: { limit: 30, ttl: 60_000 } })
  @Get(':code')
  async get(@Param('code') raw: string) {
    const code = normaliseGroupCode(raw);
    const g = code ? await this.prisma.groupPlan.findUnique({ where: { code } }) : null;
    if (!g || groupExpired(g.date, ukTodayStr())) throw new NotFoundException('No group plan with that code. Check it with whoever shared it.');
    return groupView(g);
  }

  @Public()
  @Throttle({ default: { limit: 30, ttl: 60_000 } })
  @Put(':code')
  async update(@Param('code') raw: string, @Body() b: any) {
    const code = normaliseGroupCode(raw);
    const g = code ? await this.prisma.groupPlan.findUnique({ where: { code } }) : null;
    if (!g || groupExpired(g.date, ukTodayStr())) throw new NotFoundException('No group plan with that code.');
    const data: Record<string, unknown> = {};
    if (b?.sessionIds !== undefined) data.sessionIds = cleanSessionIds(b.sessionIds);
    if (b?.name !== undefined) data.name = typeof b.name === 'string' && b.name.trim() ? b.name.trim().slice(0, 60) : null;
    if (b?.meet !== undefined) {
      try { Object.assign(data, cleanMeet(b.meet)); } catch (e) { throw bad(e); }
    }
    return groupView(await this.prisma.groupPlan.update({ where: { code: g.code }, data }));
  }
}

/** Ratings from guests. Only staff see them. */
@ApiTags('ratings')
@Controller('ratings')
export class RatingsController {
  constructor(private readonly prisma: PrismaService) {}

  @Public()
  @Throttle({ default: { limit: 20, ttl: 60_000 } })
  @Post()
  async rate(@Body() b: any) {
    let r;
    try { r = cleanRating(b, ukTodayStr()); } catch (e) { throw bad(e); }
    if (r.kind === 'attraction' && !(await this.prisma.attraction.findUnique({ where: { id: r.targetId }, select: { id: true } }))) throw new BadRequestException('Unknown show.');
    if (r.kind === 'restaurant' && !(await this.prisma.restaurant.findUnique({ where: { id: r.targetId }, select: { id: true } }))) throw new BadRequestException('Unknown restaurant.');
    const { deviceKey, kind, targetId, date, ...rest } = r;
    await this.prisma.rating.upsert({
      where: { deviceKey_kind_targetId_date: { deviceKey, kind, targetId, date } },
      create: { deviceKey, kind, targetId, date, ...rest },
      update: rest,
    });
    return { ok: true };
  }
}

/** Staff: the guest-feature settings, the passport's stamps, and what guests rated. */
@ApiTags('admin-guest')
@ApiBearerAuth()
@UseGuards(PermissionsGuard)
@Controller('admin/guest')
export class GuestAdminController {
  constructor(
    private readonly prisma: PrismaService,
    private readonly guest: GuestService,
  ) {}

  @RequirePermission('content')
  @Get('settings')
  settings() {
    return this.guest.settings();
  }

  @RequirePermission('content')
  @Put('settings')
  async saveSettings(@Body() b: any) {
    let clean;
    try { clean = cleanSettings(b ?? {}); } catch (e) { throw bad(e); }
    return this.guest.saveSettings(clean);
  }

  // ---- passport stamps (staff see the codes, to print the posters)

  @RequirePermission('content')
  @Get('stamps')
  async stamps() {
    const rows = await this.prisma.passportStamp.findMany({ orderBy: [{ sortOrder: 'asc' }, { name: 'asc' }] });
    return rows.map((r) => ({ ...r, link: stampLink(r.code) }));
  }

  private stampData(b: any) {
    const data: Record<string, unknown> = {};
    if (b?.name !== undefined) {
      const name = typeof b.name === 'string' ? b.name.trim().slice(0, 60) : '';
      if (!name) throw new BadRequestException('Give the stamp a name.');
      data.name = name;
    }
    if (b?.clue !== undefined) data.clue = typeof b.clue === 'string' && b.clue.trim() ? b.clue.trim().slice(0, 200) : null;
    if (b?.emoji !== undefined) data.emoji = typeof b.emoji === 'string' && b.emoji.trim() ? [...b.emoji.trim()].slice(0, 4).join('') : '⭐';
    if (b?.poiId !== undefined) data.poiId = typeof b.poiId === 'string' && b.poiId ? b.poiId : null;
    if (b?.sortOrder !== undefined) data.sortOrder = Number.isFinite(Number(b.sortOrder)) ? Math.round(Number(b.sortOrder)) : 0;
    if (b?.active !== undefined) data.active = b.active === true;
    return data;
  }

  @RequirePermission('content')
  @Post('stamps')
  async addStamp(@Body() b: any) {
    if (!b?.name) throw new BadRequestException('Give the stamp a name.');
    const data = this.stampData(b) as any;
    for (let i = 0; i < 5; i++) {
      try {
        const r = await this.prisma.passportStamp.create({ data: { ...data, code: newStampCode() } });
        return { ...r, link: stampLink(r.code) };
      } catch (e: any) {
        if (e?.code !== 'P2002') throw e;
      }
    }
    throw new BadRequestException('Could not make a code. Try again.');
  }

  @RequirePermission('content')
  @Patch('stamps/:id')
  async editStamp(@Param('id') id: string, @Body() b: any) {
    const r = await this.prisma.passportStamp.update({ where: { id }, data: this.stampData(b) });
    return { ...r, link: stampLink(r.code) };
  }

  /** A new code for a stamp whose poster was copied or photographed: the old poster stops working. */
  @RequirePermission('content')
  @Post('stamps/:id/new-code')
  async newCode(@Param('id') id: string) {
    const r = await this.prisma.passportStamp.update({ where: { id }, data: { code: newStampCode() } });
    return { ...r, link: stampLink(r.code) };
  }

  @RequirePermission('content')
  @Delete('stamps/:id')
  async deleteStamp(@Param('id') id: string) {
    await this.prisma.passportStamp.delete({ where: { id } });
    return { ok: true };
  }

  // ---- ratings

  private since(days: unknown) {
    const n = Math.min(400, Math.max(1, Number(days) || 30));
    return new Date(Date.parse(`${ukTodayStr()}T00:00:00Z`) - (n - 1) * 86_400_000).toISOString().slice(0, 10);
  }

  @RequirePermission('analytics')
  @Get('ratings')
  async ratings(@Query('days') days?: string) {
    const from = this.since(days);
    const rows = await this.prisma.rating.findMany({ where: { date: { gte: from } }, select: { kind: true, targetId: true, stars: true, comment: true, recommend: true } });
    const [attractions, restaurants] = await Promise.all([
      this.prisma.attraction.findMany({ select: { id: true, name: true } }),
      this.prisma.restaurant.findMany({ select: { id: true, name: true } }),
    ]);
    const names = new Map([...attractions, ...restaurants].map((x) => [x.id, x.name]));
    const visits = rows.filter((r) => r.kind === 'visit');
    const answered = visits.filter((r) => r.recommend !== null);
    return {
      from,
      summary: summarise(rows).map((s) => ({ ...s, name: s.kind === 'visit' ? 'The whole visit' : names.get(s.targetId) ?? 'Removed' })),
      recommend: answered.length ? { yes: answered.filter((r) => r.recommend).length, answered: answered.length } : null,
    };
  }

  @RequirePermission('analytics')
  @Get('ratings/comments')
  async comments(@Query('days') days?: string, @Query('kind') kind?: string, @Query('targetId') targetId?: string) {
    const where: Record<string, unknown> = { date: { gte: this.since(days) }, comment: { not: null } };
    if (kind) where.kind = kind;
    if (targetId !== undefined && kind) where.targetId = targetId;
    const rows = await this.prisma.rating.findMany({ where, orderBy: { createdAt: 'desc' }, take: 200, select: { id: true, kind: true, targetId: true, date: true, stars: true, comment: true, recommend: true, createdAt: true } });
    return rows;
  }
}
