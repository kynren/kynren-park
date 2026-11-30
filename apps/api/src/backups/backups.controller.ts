import { BadRequestException, Body, Controller, Delete, Get, Param, Post, Res, UseGuards } from '@nestjs/common';
import { ApiBearerAuth, ApiTags } from '@nestjs/swagger';
import type { Response } from 'express';
import { PrismaService } from '../prisma/prisma.service.js';
import { CurrentUser, RequirePermission, Roles, type AuthPrincipal } from '../common/decorators.js';
import { PermissionsGuard, RolesGuard } from '../common/guards.js';
import { SnapshotService } from './snapshot.service.js';
import { databaseBackups } from './database-backups.js';

/**
 * System → Backups. Anyone with the System permission can see the snapshots, take one, compare one with the app now and
 * download it. Only admins can restore, upload or delete one.
 */
@ApiTags('admin-backups')
@ApiBearerAuth()
@RequirePermission('system')
@UseGuards(PermissionsGuard, RolesGuard)
@Controller('admin/backups')
export class BackupsController {
  constructor(
    private readonly snapshots: SnapshotService,
    private readonly prisma: PrismaService,
  ) {}

  private async nameOf(user?: AuthPrincipal): Promise<string | null> {
    if (!user?.sub) return null;
    const staff = await this.prisma.staffUser.findUnique({ where: { id: user.sub }, select: { name: true, email: true } });
    return staff?.name || staff?.email || user.email || null;
  }

  @Get('snapshots')
  list() {
    return this.snapshots.list();
  }

  @Post('snapshots')
  async take(@Body() body: { label?: string }, @CurrentUser() user?: AuthPrincipal) {
    const label = typeof body?.label === 'string' ? body.label.trim().slice(0, 120) : '';
    return this.snapshots.take('manual', { label: label || null, by: await this.nameOf(user) });
  }

  @Get('snapshots/:id')
  detail(@Param('id') id: string) {
    return this.snapshots.detail(id);
  }

  @Get('snapshots/:id/download')
  async download(@Param('id') id: string, @Res() res: Response) {
    const { row, file } = await this.snapshots.file(id);
    const stamp = row.createdAt.toISOString().slice(0, 16).replace(/[-:]/g, '').replace('T', '-');
    res.setHeader('Content-Type', 'application/json; charset=utf-8');
    res.setHeader('Content-Disposition', `attachment; filename="kynren-content-${stamp}.json"`);
    res.setHeader('Cache-Control', 'no-store');
    res.send(JSON.stringify(file));
  }

  @Roles('ADMIN')
  @Post('snapshots/import')
  async import(@Body() body: { file?: unknown }, @CurrentUser() user?: AuthPrincipal) {
    try {
      return await this.snapshots.importFile(body?.file, await this.nameOf(user));
    } catch (e: any) {
      throw new BadRequestException(e?.message || 'That file is not a content snapshot.');
    }
  }

  @Roles('ADMIN')
  @Post('snapshots/:id/restore')
  async restore(@Param('id') id: string, @Body() body: { confirm?: boolean }, @CurrentUser() user?: AuthPrincipal) {
    if (body?.confirm !== true) throw new BadRequestException('Confirm the restore first.');
    return this.snapshots.restore(id, await this.nameOf(user));
  }

  @Roles('ADMIN')
  @Delete('snapshots/:id')
  async remove(@Param('id') id: string) {
    await this.snapshots.remove(id);
    return { ok: true };
  }

  /** The nightly full-database backups (read-only: they can only be restored with the offline key). */
  @Get('database')
  database() {
    return databaseBackups();
  }
}
