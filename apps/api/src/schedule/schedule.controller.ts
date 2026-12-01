import { BadRequestException, Body, Controller, Get, Param, Patch, Query, UseGuards, UsePipes } from '@nestjs/common';
import { ApiTags, ApiBearerAuth } from '@nestjs/swagger';
import { updateSessionStatusSchema } from '@kynren/shared';
import type { UpdateSessionStatusInput } from '@kynren/shared';
import { PrismaService } from '../prisma/prisma.service.js';
import { CROWD_LEVELS, ScheduleService, type Crowd } from './schedule.service.js';
import { ZodValidationPipe } from '../common/zod-validation.pipe.js';
import { Public, RequirePermission } from '../common/decorators.js';
import { PermissionsGuard } from '../common/guards.js';
import { ukTodayStr } from '../common/uk-date.js';

@ApiTags('schedule')
@Controller('schedule')
export class ScheduleController {
  constructor(
    private readonly schedule: ScheduleService,
    private readonly prisma: PrismaService,
  ) {}

  /** Live schedule for a given date (defaults to today). Public. */
  @Public()
  @Get()
  byDate(@Query('date') date?: string) {
    return this.schedule.byDate(date && /^\d{4}-\d{2}-\d{2}$/.test(date) ? date : ukTodayStr());
  }

  /** Staff: change a session's live status → realtime + push. */
  @ApiBearerAuth()
  @RequirePermission('schedule')
  @UseGuards(PermissionsGuard)
  @Patch(':id/status')
  updateStatus(
    @Param('id') id: string,
    @Body(new ZodValidationPipe(updateSessionStatusSchema)) body: UpdateSessionStatusInput,
  ) {
    return this.schedule.updateStatus(id, body);
  }

  /** Staff: how full a show is (gates-open, filling, few-left), or null to clear it. Shown to guests at once. */
  @ApiBearerAuth()
  @RequirePermission('schedule')
  @UseGuards(PermissionsGuard)
  @Patch(':id/crowd')
  updateCrowd(@Param('id') id: string, @Body() body: { crowd?: string | null }) {
    const crowd = body?.crowd ?? null;
    if (crowd !== null && !(CROWD_LEVELS as readonly string[]).includes(crowd)) {
      throw new BadRequestException(`crowd must be one of ${CROWD_LEVELS.join(', ')}, or null`);
    }
    return this.schedule.updateCrowd(id, crowd as Crowd | null);
  }
}
