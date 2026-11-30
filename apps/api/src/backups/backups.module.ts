import { Module } from '@nestjs/common';
import { APP_INTERCEPTOR } from '@nestjs/core';
import { BackupsController } from './backups.controller.js';
import { SnapshotService } from './snapshot.service.js';
import { AutoSnapshot } from './auto-snapshot.interceptor.js';

@Module({
  controllers: [BackupsController],
  providers: [SnapshotService, { provide: APP_INTERCEPTOR, useClass: AutoSnapshot }],
  exports: [SnapshotService],
})
export class BackupsModule {}
