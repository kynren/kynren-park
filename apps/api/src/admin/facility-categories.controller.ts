import { BadRequestException, Body, Controller, Delete, Get, NotFoundException, Param, Patch, Post, Query, UseGuards } from '@nestjs/common';
import { ApiBearerAuth, ApiTags } from '@nestjs/swagger';
import { PrismaService } from '../prisma/prisma.service.js';
import { RequirePermission } from '../common/decorators.js';
import { PermissionsGuard } from '../common/guards.js';
import { BUILT_IN_CATEGORY_KEYS, cleanColor, cleanEmoji, keyFromLabel, uniqueKey } from './facility-category.util.js';

/** Facility categories: the kinds of facility pin on the map (toilets, first aid ... and any staff add). */
@ApiTags('admin')
@ApiBearerAuth()
@RequirePermission('content')
@UseGuards(PermissionsGuard)
@Controller('admin/facility-categories')
export class FacilityCategoriesController {
  constructor(private readonly prisma: PrismaService) {}

  /** Every category in order, with how many pins use it. */
  @Get()
  async list() {
    const [cats, counts] = await Promise.all([
      this.prisma.facilityCategory.findMany({ orderBy: [{ sortOrder: 'asc' }, { label: 'asc' }] }),
      this.prisma.pointOfInterest.groupBy({ by: ['type'], _count: { _all: true } }),
    ]);
    const used = new Map(counts.map((c) => [c.type, c._count._all]));
    return cats.map((c) => ({ ...c, inUse: used.get(c.key) ?? 0 }));
  }

  @Post()
  async create(@Body() b: { label?: string; emoji?: string; color?: string; visible?: boolean }) {
    const label = String(b?.label ?? '').trim();
    if (!label) throw new BadRequestException('Give the category a name.');
    if (label.length > 40) throw new BadRequestException('Keep the name under 40 characters.');
    const all = await this.prisma.facilityCategory.findMany({ select: { key: true, label: true, sortOrder: true } });
    if (all.some((c) => c.label.trim().toLowerCase() === label.toLowerCase())) throw new BadRequestException(`There is already a category called "${label}".`);
    const key = uniqueKey(keyFromLabel(label), new Set(all.map((c) => c.key)));
    return this.prisma.facilityCategory.create({
      data: {
        key,
        label,
        emoji: cleanEmoji(b?.emoji) ?? '📍',
        color: cleanColor(b?.color) ?? '#6b7690',
        visible: b?.visible ?? true,
        sortOrder: all.reduce((m, c) => Math.max(m, c.sortOrder), -1) + 1,
        builtIn: false,
      },
    });
  }

  /** Put the categories in this order (keys left out keep their place after the ones given). */
  @Post('order')
  async reorder(@Body() b: { keys?: string[] }) {
    const keys = Array.isArray(b?.keys) ? b.keys.map(String) : [];
    if (keys.length === 0) throw new BadRequestException('keys are required');
    const all = await this.prisma.facilityCategory.findMany({ orderBy: [{ sortOrder: 'asc' }, { label: 'asc' }], select: { key: true } });
    const known = new Set(all.map((c) => c.key));
    const ordered = [...keys.filter((k) => known.has(k)), ...all.map((c) => c.key).filter((k) => !keys.includes(k))];
    await this.prisma.$transaction(ordered.map((key, i) => this.prisma.facilityCategory.update({ where: { key }, data: { sortOrder: i } })));
    return { ok: true };
  }

  @Patch(':key')
  async update(@Param('key') key: string, @Body() b: { label?: string; emoji?: string; color?: string; visible?: boolean }) {
    const cat = await this.prisma.facilityCategory.findUnique({ where: { key } });
    if (!cat) throw new NotFoundException('That category does not exist.');
    const data: Record<string, unknown> = {};
    if (b.label !== undefined) {
      const label = String(b.label).trim();
      if (!label) throw new BadRequestException('Give the category a name.');
      if (label.length > 40) throw new BadRequestException('Keep the name under 40 characters.');
      const clash = await this.prisma.facilityCategory.findFirst({ where: { key: { not: key }, label: { equals: label, mode: 'insensitive' } } });
      if (clash) throw new BadRequestException(`There is already a category called "${label}".`);
      data.label = label;
    }
    if (b.emoji !== undefined) {
      const e = cleanEmoji(b.emoji);
      if (!e) throw new BadRequestException('Pick one emoji or a short symbol.');
      data.emoji = e;
    }
    if (b.color !== undefined) {
      const c = cleanColor(b.color);
      if (!c) throw new BadRequestException('The colour must look like #1b2b4b.');
      data.color = c;
    }
    if (b.visible !== undefined) data.visible = !!b.visible;
    return this.prisma.facilityCategory.update({ where: { key }, data });
  }

  /**
   * Delete a category staff added. Built-in ones cannot go (the app uses them by name). If pins still use it they
   * must be moved to another category first: pass `moveTo`.
   */
  @Delete(':key')
  async remove(@Param('key') key: string, @Query('moveTo') moveTo?: string) {
    const cat = await this.prisma.facilityCategory.findUnique({ where: { key } });
    if (!cat) throw new NotFoundException('That category does not exist.');
    if (cat.builtIn || BUILT_IN_CATEGORY_KEYS.includes(key)) throw new BadRequestException(`"${cat.label}" is built in and cannot be deleted. You can rename or hide it.`);
    const inUse = await this.prisma.pointOfInterest.count({ where: { type: key } });
    if (inUse > 0) {
      if (!moveTo) throw new BadRequestException(`${inUse} facilit${inUse === 1 ? 'y uses' : 'ies use'} "${cat.label}". Choose a category to move ${inUse === 1 ? 'it' : 'them'} to.`);
      if (moveTo === key) throw new BadRequestException('Choose a different category to move them to.');
      const target = await this.prisma.facilityCategory.findUnique({ where: { key: moveTo } });
      if (!target) throw new BadRequestException('The category to move them to does not exist.');
    }
    await this.prisma.$transaction([
      ...(inUse > 0 ? [this.prisma.pointOfInterest.updateMany({ where: { type: key }, data: { type: moveTo! } })] : []),
      this.prisma.facilityCategory.delete({ where: { key } }),
    ]);
    return { deleted: true, moved: inUse };
  }
}
