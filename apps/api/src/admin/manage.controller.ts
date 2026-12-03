import { BadRequestException, Body, Controller, Delete, Get, Param, Patch, Post, Put, UseGuards } from '@nestjs/common';
import { ApiTags, ApiBearerAuth } from '@nestjs/swagger';
import { Prisma } from '@kynren/db';
import { fitGeoCalibration, parseWalkGrid } from '@kynren/shared';
import { PrismaService } from '../prisma/prisma.service.js';
import { RequirePermission } from '../common/decorators.js';
import { PermissionsGuard } from '../common/guards.js';
import { DEFAULT_HOME_SECTIONS, resolveHomeScreen } from './home-screen.util.js';
import { IMAGE_SLOTS, DEFAULT_IMAGE } from './image-slots.js';
import { ukTodayStr } from '../common/uk-date.js';
import { ScheduleService } from '../schedule/schedule.service.js';
import { PLACE_TYPES, resolvePinType } from './facility-category.util.js';
import { SECTION_TYPE, checkLocation, locationChange, retireOwnPin } from './inside.util.js';

function slugify(s: string): string {
  return (s || '').toLowerCase().trim().replace(/[^a-z0-9]+/g, '-').replace(/(^-|-$)/g, '') || 'item';
}
function pick<T extends Record<string, unknown>>(b: T, keys: string[]): Record<string, unknown> {
  const out: Record<string, unknown> = {};
  for (const k of keys) if (b[k] !== undefined) out[k] = b[k];
  return out;
}
function dayDate(d: string) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(d)) throw new BadRequestException('date must be YYYY-MM-DD');
  return new Date(`${d}T00:00:00.000Z`);
}
function timeOn(d: string, hhmm: string) {
  if (!/^\d{2}:\d{2}$/.test(hhmm)) throw new BadRequestException('time must be HH:MM');
  return new Date(`${d}T${hhmm}:00.000Z`);
}

/**
 * Admin content management: create/edit/remove the entities the mobile app
 * reads from the sync bundle (restaurants, shows, schedule sessions, map POIs).
 * ADMIN and CONTENT staff only.
 */
/** How intense an attraction is for guests who need a calmer day; anything else is "not said". */
export const SENSORY_LEVELS = ['calm', 'lively', 'loud'] as const;
export function sensoryLevelOf(v: unknown): string | null {
  return typeof v === 'string' && (SENSORY_LEVELS as readonly string[]).includes(v) ? v : null;
}
function textOrNull(v: unknown): string | null {
  return typeof v === 'string' && v.trim() ? v.trim().slice(0, 500) : null;
}

@ApiTags('admin-manage')
@ApiBearerAuth()
@RequirePermission('content')
@UseGuards(PermissionsGuard)
@Controller('admin')
export class ManageController {
  constructor(
    private readonly prisma: PrismaService,
    private readonly schedule: ScheduleService,
  ) {}

  private async uniqueSlug(model: 'restaurant' | 'attraction' | 'shop', base: string, ignoreId?: string): Promise<string> {
    const root = slugify(base);
    let slug = root;
    for (let i = 2; i < 50; i++) {
      const existing =
        model === 'restaurant'
          ? await this.prisma.restaurant.findUnique({ where: { slug } })
          : model === 'shop'
            ? await this.prisma.shop.findUnique({ where: { slug } })
            : await this.prisma.attraction.findUnique({ where: { slug } });
      if (!existing || existing.id === ignoreId) return slug;
      slug = `${root}-${i}`;
    }
    return `${root}-${Date.now()}`;
  }

  // ---- Restaurants -----------------------------------------------------------
  @Get('restaurants')
  listRestaurants() {
    return this.prisma.restaurant.findMany({
      orderBy: { name: 'asc' },
      include: { poi: true, _count: { select: { menuItems: true } } },
    });
  }

  @Post('restaurants')
  async createRestaurant(@Body() b: any) {
    if (!b?.name) throw new BadRequestException('name is required');
    const loc = locationChange({ poiId: b.poiId || undefined, insidePoiId: b.insidePoiId || undefined });
    await checkLocation(this.prisma, loc);
    const slug = await this.uniqueSlug('restaurant', b.slug || b.name);
    return this.prisma.restaurant.create({
      data: {
        slug,
        name: b.name,
        cuisine: b.cuisine ?? null,
        description: b.description ?? null,
        priceRange: b.priceRange ?? 'MODERATE',
        openingHours: b.openingHours ?? null,
        heroImage: b.heroImage ?? null,
        images: Array.isArray(b.images) ? b.images : [],
        clickCollect: b.clickCollect ?? true,
        active: b.active ?? true,
        ...loc,
      },
    });
  }

  @Patch('restaurants/:id')
  async updateRestaurant(@Param('id') id: string, @Body() b: any) {
    const data = pick(b, ['name', 'cuisine', 'description', 'priceRange', 'openingHours', 'heroImage', 'clickCollect', 'active']);
    if (Array.isArray(b.images)) data.images = b.images;
    const loc = locationChange(b);
    await checkLocation(this.prisma, loc);
    Object.assign(data, loc);
    // moving inside a section: remember the pin it had, to take it off the map afterwards
    const hadPin = loc.insidePoiId ? (await this.prisma.restaurant.findUnique({ where: { id }, select: { poiId: true } }))?.poiId : null;
    const before = 'heroImage' in data ? await this.prisma.restaurant.findUnique({ where: { id }, select: { heroImage: true, poiId: true } }) : null;
    const saved = await this.prisma.restaurant.update({ where: { id }, data });
    await this.releaseCopiedMarker(before, saved.heroImage);
    await retireOwnPin(this.prisma, hadPin);
    return saved;
  }

  @Get('restaurants/:id')
  async getRestaurant(@Param('id') id: string) {
    const r = await this.prisma.restaurant.findUnique({
      where: { id },
      include: { poi: true, menuItems: { orderBy: { name: 'asc' } } },
    });
    if (!r) throw new BadRequestException('restaurant not found');
    return r;
  }

  @Delete('restaurants/:id')
  async deleteRestaurant(@Param('id') id: string) {
    try {
      await this.prisma.restaurant.delete({ where: { id } });
      return { deleted: true };
    } catch {
      // Existing orders block a hard delete — deactivate so it disappears from the app.
      await this.prisma.restaurant.update({ where: { id }, data: { active: false } });
      return { deleted: false, deactivated: true };
    }
  }

  // ---- Menu items (a restaurant's menu) --------------------------------------
  @Post('restaurants/:id/menu-items')
  createMenuItem(@Param('id') restaurantId: string, @Body() b: any) {
    if (!b?.name) throw new BadRequestException('name is required');
    return this.prisma.menuItem.create({
      data: {
        restaurantId,
        name: b.name,
        description: b.description ?? null,
        priceCents: Math.round(Number(b.priceCents ?? 0)),
        image: b.image ?? null,
        dietaryTags: Array.isArray(b.dietaryTags) ? b.dietaryTags : [],
        available: b.available ?? true,
      },
    });
  }

  @Patch('menu-items/:id')
  updateMenuItem(@Param('id') id: string, @Body() b: any) {
    const data = pick(b, ['name', 'description', 'image', 'available']);
    if (b.priceCents !== undefined) data.priceCents = Math.round(Number(b.priceCents));
    if (Array.isArray(b.dietaryTags)) data.dietaryTags = b.dietaryTags;
    return this.prisma.menuItem.update({ where: { id }, data });
  }

  @Delete('menu-items/:id')
  async deleteMenuItem(@Param('id') id: string) {
    try {
      await this.prisma.menuItem.delete({ where: { id } });
      return { deleted: true };
    } catch {
      await this.prisma.menuItem.update({ where: { id }, data: { available: false } });
      return { deleted: false, deactivated: true };
    }
  }

  /** Bulk-import menu items from an admin-parsed CSV — see the shared bulk-import note above deleteMenuItem's siblings for the pattern. */
  @Post('restaurants/:id/menu-items/bulk')
  async bulkCreateMenuItems(@Param('id') restaurantId: string, @Body() b: { items?: any[] }) {
    const rows = Array.isArray(b?.items) ? b.items : [];
    const valid = rows
      .map((r) => ({
        restaurantId,
        name: String(r?.name ?? '').trim(),
        description: r?.description ? String(r.description).trim() : null,
        priceCents: Math.max(0, Math.round(Number(r?.priceCents ?? 0)) || 0),
        image: r?.image ? String(r.image).trim() : null,
        dietaryTags: Array.isArray(r?.dietaryTags) ? r.dietaryTags.filter(Boolean).map(String) : [],
        available: r?.available === undefined ? true : Boolean(r.available),
      }))
      .filter((r) => r.name);
    if (valid.length > 0) await this.prisma.menuItem.createMany({ data: valid });
    return { created: valid.length, skipped: rows.length - valid.length };
  }

  // ---- Shops -----------------------------------------------------------------
  @Get('shops')
  listShops() {
    return this.prisma.shop.findMany({
      orderBy: { name: 'asc' },
      include: { poi: true, _count: { select: { items: true } } },
    });
  }

  @Get('shops/:id')
  async getShop(@Param('id') id: string) {
    const s = await this.prisma.shop.findUnique({
      where: { id },
      include: { poi: true, items: { orderBy: [{ sortOrder: 'asc' }, { name: 'asc' }] } },
    });
    if (!s) throw new BadRequestException('shop not found');
    return s;
  }

  @Post('shops')
  async createShop(@Body() b: any) {
    if (!b?.name) throw new BadRequestException('name is required');
    const loc = locationChange({ poiId: b.poiId || undefined, insidePoiId: b.insidePoiId || undefined });
    await checkLocation(this.prisma, loc);
    const slug = await this.uniqueSlug('shop', b.slug || b.name);
    return this.prisma.shop.create({
      data: {
        slug,
        name: b.name,
        category: b.category ?? null,
        description: b.description ?? null,
        openingHours: b.openingHours ?? null,
        heroImage: b.heroImage ?? null,
        images: Array.isArray(b.images) ? b.images : [],
        active: b.active ?? true,
        ...loc,
      },
    });
  }

  @Patch('shops/:id')
  async updateShop(@Param('id') id: string, @Body() b: any) {
    const data = pick(b, ['name', 'category', 'description', 'openingHours', 'heroImage', 'active']);
    if (Array.isArray(b.images)) data.images = b.images;
    const loc = locationChange(b);
    await checkLocation(this.prisma, loc);
    Object.assign(data, loc);
    // moving inside a section: remember the pin it had, to take it off the map afterwards
    const hadPin = loc.insidePoiId ? (await this.prisma.shop.findUnique({ where: { id }, select: { poiId: true } }))?.poiId : null;
    const before = 'heroImage' in data ? await this.prisma.shop.findUnique({ where: { id }, select: { heroImage: true, poiId: true } }) : null;
    const saved = await this.prisma.shop.update({ where: { id }, data });
    await this.releaseCopiedMarker(before, saved.heroImage);
    await retireOwnPin(this.prisma, hadPin);
    return saved;
  }

  @Delete('shops/:id')
  async deleteShop(@Param('id') id: string) {
    try {
      await this.prisma.shop.delete({ where: { id } });
      return { deleted: true };
    } catch {
      await this.prisma.shop.update({ where: { id }, data: { active: false } });
      return { deleted: false, deactivated: true };
    }
  }

  // ---- Shop items (products, with optional varieties) ------------------------
  @Post('shops/:id/items')
  createShopItem(@Param('id') shopId: string, @Body() b: any) {
    if (!b?.name) throw new BadRequestException('name is required');
    return this.prisma.shopItem.create({
      data: {
        shopId,
        name: b.name,
        description: b.description ?? null,
        image: b.image ?? null,
        priceCents: Math.round(Number(b.priceCents ?? 0)),
        variants: this.cleanVariants(b.variants),
        available: b.available ?? true,
        sortOrder: Number(b.sortOrder ?? 0),
      },
    });
  }

  @Patch('shop-items/:id')
  updateShopItem(@Param('id') id: string, @Body() b: any) {
    const data = pick(b, ['name', 'description', 'image', 'available']);
    if (b.priceCents !== undefined) data.priceCents = Math.round(Number(b.priceCents));
    if (b.sortOrder !== undefined) data.sortOrder = Number(b.sortOrder);
    if (b.variants !== undefined) data.variants = this.cleanVariants(b.variants);
    return this.prisma.shopItem.update({ where: { id }, data });
  }

  @Delete('shop-items/:id')
  async deleteShopItem(@Param('id') id: string) {
    await this.prisma.shopItem.delete({ where: { id } });
    return { deleted: true };
  }

  /** Bulk-import stock items from an admin-parsed CSV. */
  @Post('shops/:id/items/bulk')
  async bulkCreateShopItems(@Param('id') shopId: string, @Body() b: { items?: any[] }) {
    const rows = Array.isArray(b?.items) ? b.items : [];
    const valid = rows
      .map((r, i) => ({
        shopId,
        name: String(r?.name ?? '').trim(),
        description: r?.description ? String(r.description).trim() : null,
        image: r?.image ? String(r.image).trim() : null,
        priceCents: Math.max(0, Math.round(Number(r?.priceCents ?? 0)) || 0),
        variants: this.cleanVariants(r?.variants),
        available: r?.available === undefined ? true : Boolean(r.available),
        sortOrder: Number(r?.sortOrder ?? i),
      }))
      .filter((r) => r.name);
    if (valid.length > 0) await this.prisma.shopItem.createMany({ data: valid });
    return { created: valid.length, skipped: rows.length - valid.length };
  }

  /** Normalise the product varieties array to [{ name, priceCents? }]. */
  private cleanVariants(v: unknown): { name: string; priceCents?: number }[] {
    if (!Array.isArray(v)) return [];
    return v
      .map((x: any) => ({
        name: String(x?.name ?? '').trim(),
        ...(x?.priceCents !== undefined && x?.priceCents !== null && x?.priceCents !== ''
          ? { priceCents: Math.round(Number(x.priceCents)) }
          : {}),
      }))
      .filter((x) => x.name);
  }

  // ---- Shows / Attractions ---------------------------------------------------
  @Get('attractions')
  listAttractions() {
    return this.prisma.attraction.findMany({ orderBy: { sortOrder: 'asc' }, include: { poi: true } });
  }

  @Post('attractions')
  async createAttraction(@Body() b: any) {
    if (!b?.name) throw new BadRequestException('name is required');
    const loc = locationChange({ poiId: b.poiId || undefined, insidePoiId: b.insidePoiId || undefined });
    await checkLocation(this.prisma, loc);
    const slug = await this.uniqueSlug('attraction', b.slug || b.name);
    return this.prisma.attraction.create({
      data: {
        slug,
        name: b.name,
        category: b.category ?? 'OTHER',
        tagline: b.tagline ?? null,
        synopsis: b.synopsis ?? '',
        durationMins: Number(b.durationMins ?? 30),
        heroImage: b.heroImage ?? null,
        images: Array.isArray(b.images) ? b.images : [],
        wheelchairAccessible: b.wheelchairAccessible ?? true,
        hasAudioDescription: b.hasAudioDescription ?? false,
        hasCaptioning: b.hasCaptioning ?? false,
        hasBSL: b.hasBSL ?? false,
        sensoryNotes: b.sensoryNotes ?? null,
        sensoryLevel: sensoryLevelOf(b.sensoryLevel),
        loudMoments: textOrNull(b.loudMoments),
        covered: b.covered === true,
        canOverlap: b.canOverlap === true,
        sortOrder: Number(b.sortOrder ?? 0),
        active: b.active ?? true,
        ...loc,
      },
    });
  }

  @Patch('attractions/:id')
  async updateAttraction(@Param('id') id: string, @Body() b: any) {
    const data = pick(b, [
      'name', 'category', 'tagline', 'synopsis', 'heroImage', 'wheelchairAccessible',
      'hasAudioDescription', 'hasCaptioning', 'hasBSL', 'sensoryNotes', 'active',
    ]);
    if (b.durationMins !== undefined) data.durationMins = Number(b.durationMins);
    if (b.sortOrder !== undefined) data.sortOrder = Number(b.sortOrder);
    const loc = locationChange(b);
    await checkLocation(this.prisma, loc);
    Object.assign(data, loc);
    // moving inside a section: remember the pin it had, to take it off the map afterwards
    const hadPin = loc.insidePoiId ? (await this.prisma.attraction.findUnique({ where: { id }, select: { poiId: true } }))?.poiId : null;
    if (Array.isArray(b.images)) data.images = b.images;
    if (b.sensoryLevel !== undefined) data.sensoryLevel = sensoryLevelOf(b.sensoryLevel);
    if (b.loudMoments !== undefined) data.loudMoments = textOrNull(b.loudMoments);
    if (b.covered !== undefined) data.covered = b.covered === true;
    if (b.canOverlap !== undefined) data.canOverlap = b.canOverlap === true;
    const before = 'heroImage' in data ? await this.prisma.attraction.findUnique({ where: { id }, select: { heroImage: true, poiId: true } }) : null;
    const saved = await this.prisma.attraction.update({ where: { id }, data });
    await this.releaseCopiedMarker(before, saved.heroImage);
    await retireOwnPin(this.prisma, hadPin);
    return saved;
  }

  /**
   * A map pin shows its attraction's (restaurant's, shop's) featured picture unless an admin gave the pin a picture of
   * its own. Pins placed before that rule carry a copy of the featured picture in `image`; when the featured picture
   * changes, such a copy is dropped so the pin follows the new picture. A pin picture that differs from the old featured
   * picture was chosen on purpose and is kept.
   */
  private async releaseCopiedMarker(before: { heroImage: string | null; poiId: string | null } | null, heroNow: string | null) {
    if (!before?.poiId || !before.heroImage || before.heroImage === heroNow) return;
    await this.prisma.pointOfInterest.updateMany({ where: { id: before.poiId, image: before.heroImage }, data: { image: null } });
  }

  @Delete('attractions/:id')
  async deleteAttraction(@Param('id') id: string) {
    try {
      await this.prisma.attraction.delete({ where: { id } });
      return { deleted: true };
    } catch {
      await this.prisma.attraction.update({ where: { id }, data: { active: false } });
      return { deleted: false, deactivated: true };
    }
  }

  // ---- Program schedule (sessions) ------------------------------------------
  @Get('sessions')
  listSessions() {
    return this.prisma.showSession.findMany({
      orderBy: { startTime: 'asc' },
      include: { attraction: { select: { id: true, name: true, category: true } } },
    });
  }

  @Post('sessions')
  createSession(@Body() b: any) {
    if (!b?.attractionId || !b?.date || !b?.start || !b?.end) {
      throw new BadRequestException('attractionId, date, start and end are required');
    }
    return this.prisma.showSession.create({
      data: {
        attractionId: b.attractionId,
        date: dayDate(b.date),
        startTime: timeOn(b.date, b.start),
        endTime: timeOn(b.date, b.end),
        status: b.status ?? 'SCHEDULED',
        capacity: b.capacity != null ? Number(b.capacity) : null,
      },
    });
  }

  /** Bulk-create a session across a date range on selected weekdays. */
  @Post('sessions/recurring')
  async createRecurring(@Body() b: any) {
    if (!b?.attractionId || !b?.startDate || !b?.endDate || !b?.start || !b?.end) {
      throw new BadRequestException('attractionId, startDate, endDate, start and end are required');
    }
    const days: number[] = Array.isArray(b.days) && b.days.length ? b.days.map(Number) : [0, 1, 2, 3, 4, 5, 6];
    const start = dayDate(b.startDate);
    const end = dayDate(b.endDate);
    if (end < start) throw new BadRequestException('endDate must be on or after startDate');
    const rows: { attractionId: string; date: Date; startTime: Date; endTime: Date; status: any }[] = [];
    const d = new Date(start);
    let guard = 0;
    while (d <= end && guard < 400) {
      if (days.includes(d.getUTCDay())) {
        const ymd = d.toISOString().slice(0, 10);
        rows.push({ attractionId: b.attractionId, date: dayDate(ymd), startTime: timeOn(ymd, b.start), endTime: timeOn(ymd, b.end), status: b.status ?? 'SCHEDULED' });
      }
      d.setUTCDate(d.getUTCDate() + 1);
      guard++;
    }
    if (rows.length === 0) throw new BadRequestException('No dates match the selected weekdays in that range');
    await this.prisma.showSession.createMany({ data: rows });
    return { created: rows.length };
  }

  // `id` here is whatever the Shows page last loaded from GET /schedule —
  // for a session nobody has ever edited before, that's the synthetic
  // `${weeklySessionId}:${date}` id ScheduleService.byDate() hands out for a
  // still-untouched weekly slot (no real ShowSession row exists yet for that
  // specific date). resolveOrCreateSession creates one from the weekly
  // template on first edit; every edit after that hits the real row directly.
  @Patch('sessions/:id')
  async updateSession(@Param('id') id: string, @Body() b: any) {
    const existing = await this.schedule.resolveOrCreateSession(id);
    const data: Record<string, unknown> = {};
    const d = b.date ?? existing.date.toISOString().slice(0, 10);
    if (b.date) data.date = dayDate(b.date);
    if (b.start) data.startTime = timeOn(d, b.start);
    if (b.end) data.endTime = timeOn(d, b.end);
    if (b.status) data.status = b.status;
    if (b.capacity !== undefined) data.capacity = b.capacity != null ? Number(b.capacity) : null;
    return this.prisma.showSession.update({ where: { id: existing.id }, data });
  }

  @Delete('sessions/:id')
  async deleteSession(@Param('id') id: string) {
    // A session that was never edited only exists as a synthetic weekly
    // materialisation, not a real row — nothing to delete (see updateSession).
    const existing = await this.schedule.findRealSessionIfAny(id);
    if (!existing) return { deleted: false };
    await this.prisma.showSession.delete({ where: { id: existing.id } });
    return { deleted: true };
  }

  // ---- Weekly programme (day-of-week schedule) ------------------------------
  @Get('weekly-sessions')
  listWeekly() {
    return this.prisma.weeklySession.findMany({
      orderBy: [{ dayOfWeek: 'asc' }, { start: 'asc' }],
      include: { attraction: { select: { id: true, name: true, category: true } } },
    });
  }

  /** Create a weekly session on one or more days of the week. */
  @Post('weekly-sessions')
  async createWeekly(@Body() b: any) {
    if (!b?.attractionId || !b?.start || !b?.end) throw new BadRequestException('attractionId, start and end are required');
    if (!/^\d{2}:\d{2}$/.test(b.start) || !/^\d{2}:\d{2}$/.test(b.end)) throw new BadRequestException('start and end must be HH:MM');
    const days: number[] = Array.isArray(b.days) && b.days.length ? b.days.map(Number) : [Number(b.dayOfWeek)];
    const valid = days.filter((d) => Number.isInteger(d) && d >= 0 && d <= 6);
    if (valid.length === 0) throw new BadRequestException('Select at least one day of the week');
    await this.prisma.weeklySession.createMany({
      data: valid.map((dayOfWeek) => ({ attractionId: b.attractionId, dayOfWeek, start: b.start, end: b.end, status: b.status ?? 'SCHEDULED' })),
    });
    return { created: valid.length };
  }

  @Patch('weekly-sessions/:id')
  updateWeekly(@Param('id') id: string, @Body() b: any) {
    const data = pick(b, ['start', 'end', 'status']);
    if (b.dayOfWeek !== undefined) data.dayOfWeek = Number(b.dayOfWeek);
    return this.prisma.weeklySession.update({ where: { id }, data });
  }

  @Delete('weekly-sessions/:id')
  async deleteWeekly(@Param('id') id: string) {
    await this.prisma.weeklySession.delete({ where: { id } });
    return { deleted: true };
  }

  // ---- Map POIs / hotspots ---------------------------------------------------
  @Get('pois')
  listPois() {
    return this.prisma.pointOfInterest.findMany({ orderBy: { name: 'asc' } });
  }

  /** A pin type must be ATTRACTION, RESTAURANT or a facility category that exists. */
  private async checkedPinType(type: unknown): Promise<string> {
    const t = String(type ?? '').trim().toUpperCase();
    if ((PLACE_TYPES as readonly string[]).includes(t)) return t;
    const cat = t ? await this.prisma.facilityCategory.findUnique({ where: { key: t }, select: { key: true } }) : null;
    if (!cat) throw new BadRequestException(`"${String(type ?? '')}" is not a facility category. Add it under App Settings → Facility categories first.`);
    return cat.key;
  }

  private async insideCount(poiId: string): Promise<number> {
    const where = { insidePoiId: poiId };
    const n = await Promise.all([this.prisma.attraction.count({ where }), this.prisma.restaurant.count({ where }), this.prisma.shop.count({ where })]);
    return n[0] + n[1] + n[2];
  }

  @Post('pois')
  async createPoi(@Body() b: any) {
    if (!b?.name || b?.lat == null || b?.lng == null) {
      throw new BadRequestException('name, lat and lng are required');
    }
    const type = await this.checkedPinType(b.type ?? 'INFO');
    return this.prisma.pointOfInterest.create({
      data: {
        type,
        name: b.name,
        description: b.description ?? null,
        lat: Number(b.lat),
        lng: Number(b.lng),
        mapZone: b.mapZone ?? null,
        icon: b.icon ?? null,
        color: b.color ?? null,
        image: b.image ?? null,
        heroImage: b.heroImage ?? null,
        images: Array.isArray(b.images) ? b.images : [],
        openingHours: b.openingHours ?? null,
      },
    });
  }

  @Patch('pois/:id')
  async updatePoi(@Param('id') id: string, @Body() b: any) {
    const data = pick(b, ['type', 'name', 'description', 'mapZone', 'icon', 'color', 'image', 'heroImage', 'openingHours']);
    if (b.type !== undefined) data.type = await this.checkedPinType(b.type);
    if (data.type !== undefined && data.type !== SECTION_TYPE && (await this.insideCount(id)) > 0) {
      throw new BadRequestException('This park section has places inside it. Move them out before changing its type.');
    }
    if (b.lat !== undefined) data.lat = Number(b.lat);
    if (b.lng !== undefined) data.lng = Number(b.lng);
    if (Array.isArray(b.images)) data.images = b.images;
    return this.prisma.pointOfInterest.update({ where: { id }, data });
  }

  @Delete('pois/:id')
  async deletePoi(@Param('id') id: string) {
    // Disconnect any attraction/restaurant that references this POI, otherwise
    // the foreign key blocks deletion ("unable to remove hotspot").
    await this.prisma.attraction.updateMany({ where: { poiId: id }, data: { poiId: null } });
    await this.prisma.restaurant.updateMany({ where: { poiId: id }, data: { poiId: null } });
    await this.prisma.shop.updateMany({ where: { poiId: id }, data: { poiId: null } });
    // places inside a deleted section stay, without a location until staff give them one
    await this.prisma.attraction.updateMany({ where: { insidePoiId: id }, data: { insidePoiId: null } });
    await this.prisma.restaurant.updateMany({ where: { insidePoiId: id }, data: { insidePoiId: null } });
    await this.prisma.shop.updateMany({ where: { insidePoiId: id }, data: { insidePoiId: null } });
    await this.prisma.pointOfInterest.delete({ where: { id } });
    return { deleted: true };
  }

  /** Bulk-import facilities (POI hotspots) from an admin-parsed CSV. */
  @Post('pois/bulk')
  async bulkCreatePois(@Body() b: { items?: any[] }) {
    const rows = Array.isArray(b?.items) ? b.items : [];
    // a spreadsheet may give the category's key (RESTROOM) or its name (Toilets); anything unknown becomes Information
    const categories = await this.prisma.facilityCategory.findMany({ select: { key: true, label: true } });
    const valid = rows
      .map((r) => ({
        type: resolvePinType(r?.type, categories, 'INFO'),
        name: String(r?.name ?? '').trim(),
        description: r?.description ? String(r.description).trim() : null,
        lat: Number(r?.lat),
        lng: Number(r?.lng),
        mapZone: r?.mapZone ? String(r.mapZone).trim() : null,
        color: r?.color ? String(r.color).trim() : null,
        openingHours: r?.openingHours ? String(r.openingHours).trim() : null,
      }))
      .filter((r) => r.name && Number.isFinite(r.lat) && Number.isFinite(r.lng));
    if (valid.length > 0) await this.prisma.pointOfInterest.createMany({ data: valid });
    return { created: valid.length, skipped: rows.length - valid.length };
  }

  // ---- Park maps (multiple; one default drives the mobile base map) ---------
  @Get('maps')
  listMaps() {
    return this.prisma.parkMap.findMany({ orderBy: [{ isDefault: 'desc' }, { createdAt: 'asc' }] });
  }

  @Post('maps')
  async createMap(@Body() b: any) {
    if (!b?.name) throw new BadRequestException('name is required');
    const count = await this.prisma.parkMap.count();
    const makeDefault = b.isDefault === true || count === 0; // first map is default
    if (makeDefault) await this.prisma.parkMap.updateMany({ data: { isDefault: false } });
    return this.prisma.parkMap.create({ data: { name: b.name, imageUrl: b.imageUrl || null, isDefault: makeDefault } });
  }

  @Patch('maps/:id')
  updateMap(@Param('id') id: string, @Body() b: any) {
    const data = pick(b, ['name']);
    if (b.imageUrl !== undefined) data.imageUrl = b.imageUrl || null; // null clears the image
    if (b.bgColor !== undefined) data.bgColor = b.bgColor || null; // edge fill colour
    // The walkable area belongs to one picture: a new or removed image drops the old one unless a fresh one comes with it.
    if (b.imageUrl !== undefined) data.walkGrid = Prisma.DbNull;
    // Likewise the landmarks: they were marked on the old picture.
    if (b.imageUrl !== undefined) data.geoCalibration = Prisma.DbNull;
    if (b.geoCalibration !== undefined) {
      if (b.geoCalibration === null) {
        data.geoCalibration = Prisma.DbNull;
      } else {
        // Only the landmarks are taken from the request; the fit is always worked out here.
        const fit = fitGeoCalibration(Array.isArray(b.geoCalibration?.points) ? b.geoCalibration.points : []);
        if (!fit.ok) throw new BadRequestException(fit.error);
        data.geoCalibration = fit.calibration as unknown as Prisma.InputJsonValue;
      }
    }
    if (b.walkGrid !== undefined) {
      if (b.walkGrid === null) {
        data.walkGrid = Prisma.DbNull;
      } else {
        const grid = parseWalkGrid(b.walkGrid);
        if (!grid) throw new BadRequestException('walkGrid is not a valid walkable-area grid');
        data.walkGrid = grid as unknown as Prisma.InputJsonValue;
      }
    }
    return this.prisma.parkMap.update({ where: { id }, data });
  }

  @Post('maps/:id/default')
  async setDefaultMap(@Param('id') id: string) {
    await this.prisma.$transaction([
      this.prisma.parkMap.updateMany({ data: { isDefault: false } }),
      this.prisma.parkMap.update({ where: { id }, data: { isDefault: true } }),
    ]);
    return { ok: true };
  }

  @Delete('maps/:id')
  async deleteMap(@Param('id') id: string) {
    const map = await this.prisma.parkMap.findUnique({ where: { id } });
    await this.prisma.parkMap.delete({ where: { id } });
    // Promote another map to default if we removed the default one.
    if (map?.isDefault) {
      const next = await this.prisma.parkMap.findFirst({ orderBy: { createdAt: 'asc' } });
      if (next) await this.prisma.parkMap.update({ where: { id: next.id }, data: { isDefault: true } });
    }
    return { deleted: true };
  }

  // ---- Map configuration (customer marker, bounds, base image) --------------
  @Get('map-config')
  async getMapConfig() {
    const existing = await this.prisma.mapConfig.findFirst();
    if (existing) return existing;
    return this.prisma.mapConfig.create({ data: { singleton: true } });
  }

  @Patch('map-config')
  async updateMapConfig(@Body() b: any) {
    const existing = await this.prisma.mapConfig.findFirst();
    const data = pick(b, ['markerColor', 'markerStyle', 'mapImageUrl']);
    for (const k of ['minLat', 'maxLat', 'minLng', 'maxLng', 'initialZoom', 'maxZoom', 'centerLat', 'centerLng']) {
      if (b[k] !== undefined) data[k] = b[k] === null ? null : Number(b[k]);
    }
    if (typeof b?.popupAnimation === 'string' && ['none', 'fade', 'scale', 'slide', 'bounce'].includes(b.popupAnimation)) data.popupAnimation = b.popupAnimation;
    if (existing) return this.prisma.mapConfig.update({ where: { id: existing.id }, data });
    return this.prisma.mapConfig.create({ data: { singleton: true, ...data } });
  }

  // ---- Push notification templates ------------------------------------------
  @Get('notification-templates')
  listTemplates() {
    return this.prisma.notificationTemplate.findMany({ orderBy: { createdAt: 'desc' } });
  }

  @Post('notification-templates')
  createTemplate(@Body() b: any) {
    if (!b?.name || !b?.title || !b?.body) throw new BadRequestException('name, title and body are required');
    return this.prisma.notificationTemplate.create({
      data: {
        name: b.name, action: b.action ?? 'CUSTOM', title: b.title, body: b.body,
        deepLink: b.deepLink ?? null, sound: b.sound ?? true, active: b.active ?? true,
      },
    });
  }

  @Patch('notification-templates/:id')
  updateTemplate(@Param('id') id: string, @Body() b: any) {
    const data = pick(b, ['name', 'action', 'title', 'body', 'deepLink', 'sound', 'active']);
    return this.prisma.notificationTemplate.update({ where: { id }, data });
  }

  @Delete('notification-templates/:id')
  async deleteTemplate(@Param('id') id: string) {
    await this.prisma.notificationTemplate.delete({ where: { id } });
    return { deleted: true };
  }

  // ---- Managed images (super-admin swaps decorative images) -----------------
  @Get('images')
  async listImages() {
    const rows = await this.prisma.managedImage.findMany();
    const byKey = new Map(rows.map((r) => [r.key, r]));
    return IMAGE_SLOTS.map((s) => {
      const r = byKey.get(s.key);
      return {
        ...s,
        imageUrl: r?.imageUrl ?? DEFAULT_IMAGE.imageUrl,
        imageUrlDark: r?.imageUrlDark ?? DEFAULT_IMAGE.imageUrlDark,
        fit: r?.fit ?? DEFAULT_IMAGE.fit,
        position: r?.position ?? DEFAULT_IMAGE.position,
        fade: r?.fade ?? DEFAULT_IMAGE.fade,
        animation: r?.animation ?? DEFAULT_IMAGE.animation,
      };
    });
  }

  @Put('images/:key')
  upsertImage(@Param('key') key: string, @Body() b: any) {
    if (!IMAGE_SLOTS.some((s) => s.key === key)) throw new BadRequestException('unknown image slot');
    const data = pick(b, ['imageUrl', 'imageUrlDark', 'fit', 'position', 'fade', 'animation']);
    for (const k of ['imageUrl', 'imageUrlDark'] as const) if (b[k] !== undefined) data[k] = b[k] || null;
    return this.prisma.managedImage.upsert({ where: { key }, create: { key, ...data }, update: data });
  }

  // ---- Mobile home-screen designer ------------------------------------------
  @Get('home-screens')
  async listHomeScreens() {
    await resolveHomeScreen(this.prisma); // promote any due scheduled screens first
    return this.prisma.homeScreen.findMany({ orderBy: [{ isDefault: 'desc' }, { updatedAt: 'desc' }] });
  }

  @Post('home-screens')
  async createHomeScreen(@Body() b: any) {
    if (!b?.name) throw new BadRequestException('name is required');
    const count = await this.prisma.homeScreen.count();
    const makeDefault = b.isDefault === true || count === 0;
    if (makeDefault) await this.prisma.homeScreen.updateMany({ data: { isDefault: false } });
    return this.prisma.homeScreen.create({
      data: {
        name: b.name,
        isDefault: makeDefault,
        status: 'draft',
        heroType: b.heroType ?? 'none',
        heroMediaUrl: b.heroMediaUrl ?? null,
        tagline: b.tagline ?? null,
        greeting: b.greeting ?? null,
        greetingSub: b.greetingSub ?? null,
        primaryColor: b.primaryColor ?? null,
        accentColor: b.accentColor ?? null,
        sections: b.sections ?? DEFAULT_HOME_SECTIONS,
      },
    });
  }

  @Patch('home-screens/:id')
  updateHomeScreen(@Param('id') id: string, @Body() b: any) {
    const data = pick(b, ['name', 'heroType', 'heroMediaUrl', 'tagline', 'greeting', 'greetingSub', 'primaryColor', 'accentColor', 'sections']);
    // Editing a published screen returns it to draft until re-published.
    if (Object.keys(data).length) data.status = 'draft';
    return this.prisma.homeScreen.update({ where: { id }, data });
  }

  @Post('home-screens/:id/default')
  async setDefaultHomeScreen(@Param('id') id: string) {
    await this.prisma.$transaction([
      this.prisma.homeScreen.updateMany({ data: { isDefault: false } }),
      this.prisma.homeScreen.update({ where: { id }, data: { isDefault: true } }),
    ]);
    return { ok: true };
  }

  /** Publish now (no `at`) or schedule for a future ISO time (`at`). */
  @Post('home-screens/:id/publish')
  async publishHomeScreen(@Param('id') id: string, @Body() b: any) {
    const at = b?.at ? new Date(b.at) : null;
    if (at && at.getTime() > Date.now()) {
      return this.prisma.homeScreen.update({ where: { id }, data: { status: 'scheduled', publishAt: at } });
    }
    await this.prisma.homeScreen.updateMany({ data: { isDefault: false } });
    return this.prisma.homeScreen.update({
      where: { id },
      data: { status: 'published', isDefault: true, publishedAt: new Date(), publishAt: null },
    });
  }

  @Delete('home-screens/:id')
  async deleteHomeScreen(@Param('id') id: string) {
    const screen = await this.prisma.homeScreen.findUnique({ where: { id } });
    await this.prisma.homeScreen.delete({ where: { id } });
    if (screen?.isDefault) {
      const next = await this.prisma.homeScreen.findFirst({ orderBy: { updatedAt: 'desc' } });
      if (next) await this.prisma.homeScreen.update({ where: { id: next.id }, data: { isDefault: true } });
    }
    return { deleted: true };
  }

  // ---- System console: app users -------------------------------------------
  @Get('users')
  async listUsers() {
    const today = new Date(`${ukTodayStr()}T00:00:00.000Z`);
    const [users, todayBookings, pois] = await Promise.all([
      this.prisma.user.findMany({
        orderBy: { createdAt: 'desc' },
        take: 500,
        select: {
          id: true, email: true, name: true, locale: true, createdAt: true,
          lastLat: true, lastLng: true, lastSeenAt: true,
          _count: { select: { pushTokens: true, bookings: true, orders: true } },
        },
      }),
      this.prisma.booking.findMany({ where: { visitDate: today }, select: { userId: true } }),
      this.prisma.pointOfInterest.findMany({ select: { lat: true, lng: true } }),
    ]);
    const bookedToday = new Set(todayBookings.map((b) => b.userId));

    // Park bounding box (POI extent + margin) for a real geofence check.
    const lats = pois.map((p) => p.lat), lngs = pois.map((p) => p.lng);
    const box = pois.length
      ? { minLat: Math.min(...lats) - 0.004, maxLat: Math.max(...lats) + 0.004, minLng: Math.min(...lngs) - 0.006, maxLng: Math.max(...lngs) + 0.006 }
      : null;
    const cutoff = Date.now() - 45 * 60 * 1000; // "here now" = seen in the last 45 min
    const isPresent = (u: { lastLat: number | null; lastLng: number | null; lastSeenAt: Date | null }) =>
      !!(box && u.lastLat != null && u.lastLng != null && u.lastSeenAt && u.lastSeenAt.getTime() > cutoff &&
        u.lastLat >= box.minLat && u.lastLat <= box.maxLat && u.lastLng >= box.minLng && u.lastLng <= box.maxLng);

    return users.map((u) => ({
      id: u.id,
      name: u.name,
      email: u.email,
      locale: u.locale,
      createdAt: u.createdAt,
      installed: u._count.pushTokens > 0,
      devices: u._count.pushTokens,
      bookings: u._count.bookings,
      orders: u._count.orders,
      // Real presence when we have a recent in-bounds fix; else the booking proxy.
      inPark: isPresent(u) || bookedToday.has(u.id),
    }));
  }

  @Delete('users/:id')
  async deleteUser(@Param('id') id: string) {
    // Dependent rows (bookings, orders, favourites, seen, tokens, itineraries)
    // cascade from the User relation, so a single delete cleans everything up.
    await this.prisma.user.delete({ where: { id } });
    return { deleted: true };
  }

  @Post('users/bulk-delete')
  async bulkDeleteUsers(@Body() b: any) {
    const ids: string[] = Array.isArray(b?.ids) ? b.ids.filter((x: unknown) => typeof x === 'string') : [];
    if (ids.length === 0) return { deleted: 0 };
    const res = await this.prisma.user.deleteMany({ where: { id: { in: ids } } });
    return { deleted: res.count };
  }

  // ---- First-time walkthrough -------------------------------------------------
  @Get('walkthrough-config')
  async getWalkthroughConfig() {
    const existing = await this.prisma.walkthroughConfig.findFirst();
    if (existing) return existing;
    return this.prisma.walkthroughConfig.create({ data: { singleton: true } });
  }

  @Patch('walkthrough-config')
  async updateWalkthroughConfig(@Body() b: any) {
    const existing = await this.prisma.walkthroughConfig.findFirst();
    const data = { enabled: b?.enabled !== undefined ? !!b.enabled : undefined };
    if (existing) return this.prisma.walkthroughConfig.update({ where: { id: existing.id }, data });
    return this.prisma.walkthroughConfig.create({ data: { singleton: true, ...data } });
  }

  @Get('walkthrough-steps')
  listWalkthrough() {
    return this.prisma.walkthroughStep.findMany({ orderBy: [{ screen: 'asc' }, { order: 'asc' }] });
  }

  @Post('walkthrough-steps')
  createWalkthrough(@Body() b: any) {
    if (!b?.title || !b?.body) throw new BadRequestException('title and body are required');
    return this.prisma.walkthroughStep.create({
      data: {
        title: b.title,
        body: b.body,
        screen: b.screen ?? 'index',
        position: b.position ?? 'bottom',
        order: Number.isFinite(Number(b.order)) ? Number(b.order) : 0,
        active: b.active ?? true,
      },
    });
  }

  @Patch('walkthrough-steps/:id')
  updateWalkthrough(@Param('id') id: string, @Body() b: any) {
    const data = pick(b, ['title', 'body', 'screen', 'position', 'active']);
    if (b.order !== undefined) data.order = Number(b.order);
    return this.prisma.walkthroughStep.update({ where: { id }, data });
  }

  @Delete('walkthrough-steps/:id')
  async deleteWalkthrough(@Param('id') id: string) {
    await this.prisma.walkthroughStep.delete({ where: { id } });
    return { deleted: true };
  }

  // ---- System console: database stats --------------------------------------
  @Get('db-stats')
  async dbStats() {
    const [users, staff, attractions, sessions, restaurants, menuItems, orders, bookings, tickets, pois, announcements, pushTokens] =
      await Promise.all([
        this.prisma.user.count(),
        this.prisma.staffUser.count(),
        this.prisma.attraction.count(),
        this.prisma.showSession.count(),
        this.prisma.restaurant.count(),
        this.prisma.menuItem.count(),
        this.prisma.order.count(),
        this.prisma.booking.count(),
        this.prisma.ticket.count(),
        this.prisma.pointOfInterest.count(),
        this.prisma.announcement.count(),
        this.prisma.pushToken.count(),
      ]);
    return {
      generatedAt: new Date().toISOString(),
      tables: [
        { name: 'Users', rows: users }, { name: 'Staff', rows: staff },
        { name: 'Attractions', rows: attractions }, { name: 'Sessions', rows: sessions },
        { name: 'Restaurants', rows: restaurants }, { name: 'Menu items', rows: menuItems },
        { name: 'Orders', rows: orders }, { name: 'Bookings', rows: bookings },
        { name: 'Tickets', rows: tickets }, { name: 'Map POIs', rows: pois },
        { name: 'Announcements', rows: announcements }, { name: 'Push tokens', rows: pushTokens },
      ],
    };
  }

  // ---- Content pages (FAQ / info / safety / accessibility) -------------------
  private async uniqueContentSlug(base: string, ignoreId?: string): Promise<string> {
    const root = slugify(base);
    let slug = root;
    for (let i = 2; i < 50; i++) {
      const existing = await this.prisma.contentPage.findUnique({ where: { slug } });
      if (!existing || existing.id === ignoreId) return slug;
      slug = `${root}-${i}`;
    }
    return `${root}-${Date.now()}`;
  }

  @Get('content-pages')
  listContentPages() {
    return this.prisma.contentPage.findMany({ orderBy: [{ sortOrder: 'asc' }, { title: 'asc' }] });
  }

  @Post('content-pages')
  async createContentPage(@Body() b: any) {
    if (!b?.title) throw new BadRequestException('title is required');
    const slug = await this.uniqueContentSlug(b.slug || b.title);
    return this.prisma.contentPage.create({
      data: {
        slug,
        title: b.title,
        body: b.body ?? '',
        category: b.category ?? null,
        sortOrder: Number(b.sortOrder ?? 0),
        published: b.published ?? true,
      },
    });
  }

  @Patch('content-pages/:id')
  updateContentPage(@Param('id') id: string, @Body() b: any) {
    const data = pick(b, ['title', 'body', 'category', 'published']);
    if (b.sortOrder !== undefined) data.sortOrder = Number(b.sortOrder);
    return this.prisma.contentPage.update({ where: { id }, data });
  }

  @Delete('content-pages/:id')
  async deleteContentPage(@Param('id') id: string) {
    await this.prisma.contentPage.delete({ where: { id } });
    return { deleted: true };
  }
}
