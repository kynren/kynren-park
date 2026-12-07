import { BadRequestException, Body, Controller, Delete, ForbiddenException, Get, Param, Post } from '@nestjs/common';
import { ApiTags, ApiBearerAuth } from '@nestjs/swagger';
import { Throttle } from '@nestjs/throttler';
import { PrismaService } from '../prisma/prisma.service.js';
import { SmeetzService } from './smeetz.service.js';
import { SmeetzEmailLinkService } from './smeetz-email-link.service.js';
import { TicketGiftService } from './ticket-gifts.service.js';
import { CurrentUser } from '../common/decorators.js';
import type { AuthPrincipal } from '../common/decorators.js';

function guestId(user: AuthPrincipal): string {
  if (user.type !== 'user') throw new ForbiddenException('Guests only');
  return user.sub;
}

/**
 * Guest-facing wallet link for tickets bought through Smeetz's own checkout (outside this app). Additive only —
 * doesn't touch the existing in-app Booking/Ticket flow at all.
 */
@ApiTags('smeetz')
@ApiBearerAuth()
@Controller('smeetz')
export class SmeetzController {
  constructor(
    private readonly prisma: PrismaService,
    private readonly smeetz: SmeetzService,
    private readonly emailLink: SmeetzEmailLinkService,
    private readonly gifts: TicketGiftService,
  ) {}

  @Post('link')
  async link(@CurrentUser() user: AuthPrincipal, @Body() body: { reference?: string }) {
    const userId = guestId(user);
    const reference = body?.reference?.trim();
    if (!reference) throw new BadRequestException('reference is required');

    // Verify the reference actually resolves to a real Smeetz order before
    // saving it — no point linking a typo.
    const order = await this.smeetz.getOrderByReference(reference).catch(() => null);
    if (!order) throw new BadRequestException('No Smeetz order found for that reference');

    await this.prisma.smeetzLinkedOrder.upsert({
      where: { userId_orderReference: { userId, orderReference: reference } },
      create: { userId, orderReference: reference },
      update: {},
    });
    const [shown] = await this.gifts.hideGifted(userId, [{ reference, order: order as unknown }]);
    return shown.order;
  }

  /** Asks for a code to be emailed. Answers the same way whether or not the address has any bookings. */
  @Throttle({ default: { limit: 5, ttl: 60_000 } })
  @Post('email/request')
  async requestCode(@CurrentUser() user: AuthPrincipal, @Body() body: { email?: string }) {
    await this.emailLink.requestCode(guestId(user), String(body?.email ?? ''));
    return { ok: true };
  }

  @Throttle({ default: { limit: 10, ttl: 60_000 } })
  @Post('email/verify')
  async verifyCode(@CurrentUser() user: AuthPrincipal, @Body() body: { email?: string; code?: string }) {
    const userId = guestId(user);
    const done = await this.emailLink.verify(userId, String(body?.email ?? ''), String(body?.code ?? ''));
    const shown = await this.gifts.hideGifted(userId, done.orders.map((order) => ({ reference: order.reference, order: order as unknown })));
    return { ...done, orders: shown.map((b) => b.order) };
  }

  @Throttle({ default: { limit: 10, ttl: 60_000 } })
  @Post('refresh')
  async refresh(@CurrentUser() user: AuthPrincipal) {
    return this.emailLink.refresh(guestId(user));
  }

  /** A scanned ticket adds its booking, when it was bought with one of the guest's proved addresses. */
  @Throttle({ default: { limit: 10, ttl: 60_000 } })
  @Post('scan')
  async scan(@CurrentUser() user: AuthPrincipal, @Body() body: { code?: string }) {
    return this.emailLink.addByScan(guestId(user), body?.code);
  }

  /** Who the booking system says this guest is (name, phone, address), for the addresses they have proved they own. */
  @Throttle({ default: { limit: 20, ttl: 60_000 } })
  @Get('profile')
  async profile(@CurrentUser() user: AuthPrincipal) {
    return this.emailLink.profile(guestId(user));
  }

  /** The guest's bookings, without the codes of tickets they have gifted, followed by the tickets gifted to them. */
  @Get('my-orders')
  async myOrders(@CurrentUser() user: AuthPrincipal) {
    return this.gifts.bookingsOf(guestId(user));
  }

  /** Gift Ticket: hands one ticket of the guest's own booking to another email address. */
  @Throttle({ default: { limit: 10, ttl: 60_000 } })
  @Post('gifts')
  async give(@CurrentUser() user: AuthPrincipal, @Body() body: { reference?: string; ticket?: string; email?: string }) {
    return this.gifts.give(guestId(user), body ?? {});
  }

  @Throttle({ default: { limit: 20, ttl: 60_000 } })
  @Delete('gifts/:id')
  async takeBack(@CurrentUser() user: AuthPrincipal, @Param('id') id: string) {
    return this.gifts.takeBack(guestId(user), id);
  }

  /** How many gifts wait for the address on this account, until it is proved with a code. */
  @Get('gifts/waiting')
  async waiting(@CurrentUser() user: AuthPrincipal) {
    return this.gifts.waiting(guestId(user));
  }
}
