import { Module } from '@nestjs/common';
import { ScheduleModule } from '../schedule/schedule.module.js';
import { PlannerAssistantService } from './planner-assistant.service.js';
import { PlannerController } from './planner.controller.js';

@Module({
  imports: [ScheduleModule],
  providers: [PlannerAssistantService],
  controllers: [PlannerController],
})
export class PlannerModule {}
