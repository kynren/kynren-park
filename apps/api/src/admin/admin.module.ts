import { Module } from '@nestjs/common';
import { AdminController } from './admin.controller.js';
import { ManageController } from './manage.controller.js';
import { FacilityCategoriesController } from './facility-categories.controller.js';
import { SystemController } from './system.controller.js';
import { ScheduleModule } from '../schedule/schedule.module.js';

@Module({ imports: [ScheduleModule], controllers: [AdminController, ManageController, SystemController, FacilityCategoriesController] })
export class AdminModule {}
