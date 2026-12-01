import { Module } from '@nestjs/common';
import { GroupsController, GuestAdminController, RatingsController } from './guest.controller.js';
import { GuestService } from './guest.service.js';

@Module({
  controllers: [GroupsController, RatingsController, GuestAdminController],
  providers: [GuestService],
  exports: [GuestService],
})
export class GuestModule {}
