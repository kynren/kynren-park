import { Module } from '@nestjs/common';
import { SyncController } from './sync.controller.js';
import { ScheduleModule } from '../schedule/schedule.module.js';
import { GuestModule } from '../guest/guest.module.js';

@Module({ imports: [ScheduleModule, GuestModule], controllers: [SyncController] })
export class SyncModule {}
