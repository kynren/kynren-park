import { BadRequestException, Body, Controller, ForbiddenException, Get, NotFoundException, Param, Post, Res } from '@nestjs/common';
import { ApiBearerAuth, ApiTags } from '@nestjs/swagger';
import { Throttle } from '@nestjs/throttler';
import { JwtService } from '@nestjs/jwt';
import type { Response } from 'express';
import { PrismaService } from '../prisma/prisma.service.js';
import { SmeetzService } from '../smeetz/smeetz.service.js';
import { CurrentUser, Public, type AuthPrincipal } from '../common/decorators.js';
import { findTicket, googleSaveUrl, walletConfig, type WalletTicket } from './wallet.logic.js';
import { buildPkpass } from './apple-pass.js';

const DEFAULT_PARK = { lat: 54.6715, lng: -1.6785 };

/**
 * Add a ticket to Apple Wallet or Google Wallet. Off (the app hides the buttons) until the park's signing accounts are on
 * the server: see docs/WALLET.md.
 */
@ApiTags('wallet')
@Controller('wallet')
export class WalletController {
  constructor(
    private readonly prisma: PrismaService,
    private readonly smeetz: SmeetzService,
    private readonly jwt: JwtService,
  ) {}

  /** Which wallets the app may offer. */
  @Public()
  @Get('status')
  status() {
    const cfg = walletConfig();
    return { apple: !!cfg.apple, google: !!cfg.google };
  }

  /** The guest's own ticket, from their own linked bookings (the same as /smeetz/my-orders). */
  private async ticketOf(user: AuthPrincipal | undefined, reference: unknown, barcode: unknown): Promise<{ userId: string; t: WalletTicket }> {
    if (!user || user.type !== 'user') throw new ForbiddenException('Sign in to add a ticket to a wallet.');
    if (typeof reference !== 'string' || typeof barcode !== 'string' || !reference || !barcode) throw new BadRequestException('Which ticket?');
    const linked = await this.prisma.smeetzLinkedOrder.findMany({ where: { userId: user.sub, orderReference: reference } });
    const orders = await Promise.all(linked.map(async (l) => ({
      reference: l.orderReference,
      order: l.source === 'email' ? l.snapshot : await this.smeetz.getOrderByReference(l.orderReference).catch(() => null),
    })));
    const t = findTicket(orders, reference, barcode);
    if (!t) throw new NotFoundException('That ticket is not in your bookings.');
    return { userId: user.sub, t };
  }

  @ApiBearerAuth()
  @Throttle({ default: { limit: 20, ttl: 60_000 } })
  @Post('google')
  async google(@CurrentUser() user: AuthPrincipal | undefined, @Body() b: { reference?: string; ticket?: string }) {
    const cfg = walletConfig();
    if (!cfg.google) throw new NotFoundException('Google Wallet is not set up for the park yet.');
    const { t } = await this.ticketOf(user, b?.reference, b?.ticket);
    return { url: googleSaveUrl(cfg.google, t, cfg.orgName) };
  }

  /**
   * Apple Wallet opens a .pkpass from a plain link, which cannot carry the guest's sign-in, so this hands back a link that
   * works for five minutes for this one ticket.
   */
  @ApiBearerAuth()
  @Throttle({ default: { limit: 20, ttl: 60_000 } })
  @Post('apple')
  async apple(@CurrentUser() user: AuthPrincipal | undefined, @Body() b: { reference?: string; ticket?: string }) {
    if (!walletConfig().apple) throw new NotFoundException('Apple Wallet is not set up for the park yet.');
    const { userId, t } = await this.ticketOf(user, b?.reference, b?.ticket);
    const token = this.jwt.sign({ purpose: 'wallet', sub: userId, ref: t.reference, tk: t.barcode }, { secret: process.env.JWT_ACCESS_SECRET, expiresIn: '5m' });
    return { path: `/api/wallet/apple/${token}` };
  }

  @Public()
  @Throttle({ default: { limit: 20, ttl: 60_000 } })
  @Get('apple/:token')
  async applePass(@Param('token') token: string, @Res() res: Response) {
    const cfg = walletConfig();
    if (!cfg.apple) throw new NotFoundException('Apple Wallet is not set up for the park yet.');
    let claim: { purpose?: string; sub?: string; ref?: string; tk?: string };
    try {
      claim = this.jwt.verify(token, { secret: process.env.JWT_ACCESS_SECRET });
    } catch {
      throw new ForbiddenException('This link has expired. Tap "Add to Apple Wallet" again.');
    }
    if (claim.purpose !== 'wallet' || !claim.sub) throw new ForbiddenException('Not a wallet link.');
    const { t } = await this.ticketOf({ sub: claim.sub, type: 'user' }, claim.ref, claim.tk);
    const map = await this.prisma.mapConfig.findFirst({ select: { centerLat: true, centerLng: true } });
    const park = map?.centerLat != null && map?.centerLng != null ? { lat: map.centerLat, lng: map.centerLng } : DEFAULT_PARK;
    const file = buildPkpass(cfg.apple, t, cfg.orgName, park);
    res.setHeader('Content-Type', 'application/vnd.apple.pkpass');
    res.setHeader('Content-Disposition', 'attachment; filename="kynren-ticket.pkpass"');
    res.setHeader('Cache-Control', 'no-store');
    res.send(file);
  }
}
