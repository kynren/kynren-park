import { Body, Controller, Delete, Get, Param, Patch, Post, UseGuards } from '@nestjs/common';
import { ApiBearerAuth, ApiTags } from '@nestjs/swagger';
import { RequirePermission } from '../common/decorators.js';
import { PermissionsGuard } from '../common/guards.js';
import { PrismaService } from '../prisma/prisma.service.js';
import { ProgrammeService } from './programme.service.js';

/** Staff: the weekly programme and special days. */
@ApiTags('admin-programme')
@ApiBearerAuth()
@RequirePermission('content')
@UseGuards(PermissionsGuard)
@Controller('admin')
export class ProgrammeController {
  constructor(
    private readonly prisma: PrismaService,
    private readonly programme: ProgrammeService,
  ) {}

  @Get('weekly-sessions')
  listWeekly() {
    return this.prisma.weeklySession.findMany({
      orderBy: [{ dayOfWeek: 'asc' }, { start: 'asc' }],
      include: { attraction: { select: { id: true, name: true, category: true } } },
    });
  }

  @Post('weekly-sessions')
  createWeekly(@Body() b: any) {
    return this.programme.addWeekly(b);
  }

  @Post('weekly-sessions/copy')
  copyDay(@Body() b: any) {
    return this.programme.copyDay(b);
  }

  @Post('weekly-sessions/remove-repeats')
  removeRepeats(@Body() b: any) {
    return this.programme.removeRepeats(b);
  }

  @Patch('weekly-sessions/:id')
  updateWeekly(@Param('id') id: string, @Body() b: any) {
    return this.programme.editWeekly(id, b);
  }

  @Delete('weekly-sessions/:id')
  deleteWeekly(@Param('id') id: string) {
    return this.programme.removeWeekly(id);
  }

  @Get('special-days')
  specialDays() {
    return this.programme.specialDays();
  }

  @Get('special-days/:date')
  specialDay(@Param('date') date: string) {
    return this.programme.specialDay(date);
  }

  @Post('special-days')
  makeSpecial(@Body() b: any) {
    return this.programme.makeSpecial(b);
  }

  @Post('special-days/:date/slots')
  addSlot(@Param('date') date: string, @Body() b: any) {
    return this.programme.addSlot(date, b);
  }

  @Patch('special-day-slots/:id')
  editSlot(@Param('id') id: string, @Body() b: any) {
    return this.programme.editSlot(id, b);
  }

  @Delete('special-day-slots/:id')
  removeSlot(@Param('id') id: string) {
    return this.programme.removeSlot(id);
  }

  @Delete('special-days/:date')
  removeSpecial(@Param('date') date: string) {
    return this.programme.removeSpecial(date);
  }
}
