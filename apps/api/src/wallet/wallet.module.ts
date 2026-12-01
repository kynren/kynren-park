import { Module } from '@nestjs/common';
import { SmeetzModule } from '../smeetz/smeetz.module.js';
import { WalletController } from './wallet.controller.js';

@Module({ imports: [SmeetzModule], controllers: [WalletController] })
export class WalletModule {}
