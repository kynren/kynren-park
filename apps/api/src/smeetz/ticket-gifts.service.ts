import { BadRequestException, ConflictException, ForbiddenException, HttpException, HttpStatus, Injectable, Logger, NotFoundException } from '@nestjs/common';
import { PrismaService } from '../prisma/prisma.service.js';
import { MailService } from '../mail/mail.service.js';
import { PushService } from '../notifications/push.service.js';
import { SmeetzService } from './smeetz.service.js';
import { SmeetzOrderDirectory } from './order-directory.service.js';
import { GONE } from './smeetz-config.js';
import { normaliseEmail, toGuestOrder } from './order-shape.js';

/** A ticket can be given, taken back and given again, but not without end: each giving sends an email. */
export const MAX_SENDS_PER_TICKET = 6;
export const MAX_GIFTS_PER_DAY = 30;
const DAY_MS = 24 * 60 * 60_000;
const USED = /USED|REDEEM|SCANNED/i;

const parkDay = (at: Date) => at.toLocaleDateString('en-CA', { timeZone: 'Europe/London' });
const escape = (s: string) => s.replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);
const plain = (s: string) => s.replace(/[\r\n\t]+/g, ' ').trim().slice(0, 80);

/** A booking as `/smeetz/my-orders` answers it; `order` is read loosely because it can come from a stored snapshot. */
export interface Booking {
  reference: string;
  source: string;
  linkedAt: Date | null;
  order: unknown;
  gift?: { from: string };
}

function giftEmail(from: string, what: string, to: string, inApp: boolean): string {
  const how = inApp
    ? '<p>It is already in your Kynren app, under <b>My tickets</b>.</p>'
    : `<p>To collect it:</p>
      <ol>
        <li>Open the Kynren app and sign in, or create an account.</li>
        <li>Go to <b>My tickets</b> and choose <b>Find my bookings by email</b>.</li>
        <li>Enter <b>${escape(to)}</b>, then the code we send you.</li>
      </ol>`;
  return `
    <div style="font-family:system-ui,Segoe UI,Arial,sans-serif;max-width:520px;margin:0 auto;color:#22314a">
      <h2 style="color:#8f1d21">Kynren — The Storied Lands</h2>
      <p><b>${escape(from)}</b> has gifted you a ticket: ${escape(what)}.</p>
      ${how}
      <p style="color:#8a94a6;font-size:13px">If you weren't expecting this, you can ignore this email.</p>
    </div>`;
}

/**
 * Gift Ticket: the person whose email a booking was made with hands one of its tickets to someone else's account.
 *
 * Smeetz is read-only to us, so nothing changes there. What changes is whose app is sent the ticket's code: the giver's stops
 * getting it, and the receiver's gets it once they have proved the address is theirs with an emailed code.
 */
@Injectable()
export class TicketGiftService {
  private readonly logger = new Logger(TicketGiftService.name);

  constructor(
    private readonly prisma: PrismaService,
    private readonly mail: MailService,
    private readonly push: PushService,
    private readonly smeetz: SmeetzService,
    private readonly directory: SmeetzOrderDirectory,
  ) {}

  async give(userId: string, body: { reference?: unknown; ticket?: unknown; email?: unknown }) {
    const reference = typeof body.reference === 'string' ? body.reference.trim() : '';
    const barcode = typeof body.ticket === 'string' ? body.ticket.trim() : '';
    const email = normaliseEmail(body.email);
    if (!reference || !barcode) throw new BadRequestException('Which ticket?');
    if (!email || email.length > 200) throw new BadRequestException('Enter a valid email address');

    const owns = await this.prisma.smeetzLinkedOrder.findFirst({ where: { userId, orderReference: reference, source: 'email' } });
    if (!owns) throw new ForbiddenException('Only the person whose email the booking was made with can gift its tickets. Add the booking with your email first.');

    const line = await this.ticketLine(reference, barcode);
    if (!line) throw new NotFoundException('That ticket is not in your bookings.');
    const problem = await this.whyNot(line);
    if (problem) throw new BadRequestException(problem);

    const me = await this.prisma.user.findUnique({ where: { id: userId }, select: { email: true, name: true } });
    const own = await this.prisma.emailVerification.findFirst({ where: { userId, email, orderReference: null, consumedAt: { not: null } } });
    if (own || normaliseEmail(me?.email) === email) throw new BadRequestException('That is your own email address.');

    const key = { orderReference_barcode: { orderReference: reference, barcode } };
    const before = await this.prisma.ticketGift.findUnique({ where: key });
    if (before && !before.revokedAt) throw new ConflictException('This ticket is already gifted. Take it back first.');
    if (before && before.sends >= MAX_SENDS_PER_TICKET) this.tooMany('This ticket has been gifted too many times.');
    const today = await this.prisma.ticketGift.count({ where: { fromUserId: userId, createdAt: { gt: new Date(Date.now() - DAY_MS) } } });
    if (today >= MAX_GIFTS_PER_DAY) this.tooMany('That is a lot of gifts for one day. Try again tomorrow.');

    // Someone who has already proved this address gets the ticket straight away.
    const proved = await this.prisma.emailVerification.findFirst({
      where: { email, orderReference: null, consumedAt: { not: null }, userId: { not: userId } },
      orderBy: { consumedAt: 'desc' },
      select: { userId: true },
    });
    const now = new Date();
    const data = { fromUserId: userId, toEmail: email, toUserId: proved?.userId ?? null, claimedAt: proved ? now : null, revokedAt: null, createdAt: now };
    const gift = before
      ? await this.prisma.ticketGift.update({ where: { id: before.id }, data: { ...data, sends: { increment: 1 } } })
      : await this.prisma.ticketGift.create({ data: { ...data, orderReference: reference, barcode } });

    const from = plain(me?.name ?? '') || 'Someone';
    const night = line.showDate ? ` on ${line.showDate.toLocaleDateString('en-GB', { weekday: 'long', day: 'numeric', month: 'long', year: 'numeric', timeZone: 'UTC' })}` : '';
    const what = `${line.itemName}${line.priceName ? ` (${line.priceName})` : ''}${night}`;
    const { sent } = await this.mail.send(email, `${from} has gifted you a Kynren ticket`, giftEmail(from, what, email, !!proved));
    if (!sent) this.logger.warn(`A gift notice could not be emailed (gift ${gift.id}).`);
    if (proved) await this.tell(proved.userId, 'A ticket for you', `${from} has gifted you a ticket.`);

    const to = proved ? await this.prisma.user.findUnique({ where: { id: proved.userId }, select: { name: true } }) : null;
    return { id: gift.id, to: to?.name || email, claimed: !!proved, emailed: sent };
  }

  /** The giver has the ticket back: it leaves the other account, and its code returns to theirs. */
  async takeBack(userId: string, id: string) {
    const gift = await this.prisma.ticketGift.findFirst({ where: { id, fromUserId: userId, revokedAt: null } });
    if (!gift) throw new NotFoundException('That gift is not one of yours, or has already been taken back.');
    await this.prisma.ticketGift.update({ where: { id }, data: { revokedAt: new Date(), toUserId: null, claimedAt: null } });
    if (gift.toUserId) await this.tell(gift.toUserId, 'A gifted ticket was taken back', 'A ticket that was gifted to you is no longer in your account.');
    return { ok: true };
  }

  /** The guest has just proved [email] is theirs: gifts waiting for it become theirs. */
  async claim(userId: string, email: string): Promise<number> {
    const done = await this.prisma.ticketGift.updateMany({
      where: { toEmail: email, toUserId: null, revokedAt: null, fromUserId: { not: userId } },
      data: { toUserId: userId, claimedAt: new Date() },
    });
    return done.count;
  }

  pendingFor(email: string): Promise<number> {
    return this.prisma.ticketGift.count({ where: { toEmail: email, toUserId: null, revokedAt: null } });
  }

  /** Whether something is waiting for the address on this guest's account. It says how many, and nothing about them. */
  async waiting(userId: string): Promise<{ waiting: number; email: string | null }> {
    const me = await this.prisma.user.findUnique({ where: { id: userId }, select: { email: true } });
    const email = normaliseEmail(me?.email);
    if (!email) return { waiting: 0, email: null };
    const proved = await this.prisma.emailVerification.findFirst({ where: { userId, email, orderReference: null, consumedAt: { not: null } } });
    if (proved) {
      await this.claim(userId, email);
      return { waiting: 0, email };
    }
    return { waiting: await this.pendingFor(email), email };
  }

  /** Everything `/smeetz/my-orders` answers: the guest's linked bookings less what they have gifted, and what was gifted to them. */
  async bookingsOf(userId: string): Promise<Booking[]> {
    const linked = await this.prisma.smeetzLinkedOrder.findMany({ where: { userId }, orderBy: { linkedAt: 'desc' } });
    const own: Booking[] = await Promise.all(
      linked.map(async (l) => ({
        reference: l.orderReference,
        source: l.source,
        linkedAt: l.linkedAt,
        // Orders linked by a verified email, or shared by the booker, carry what the index held when last looked up;
        // ones linked by reference are read from Smeetz as before.
        order: l.source !== 'reference' ? l.snapshot : await this.smeetz.getOrderByReference(l.orderReference).catch(() => null),
      })),
    );
    const mine = new Set(linked.map((l) => l.orderReference));
    return [...(await this.hideGifted(userId, own)), ...(await this.received(userId, mine))];
  }

  /**
   * Takes the code (and barcode) off every ticket that has been gifted to somebody other than [userId], leaving a note in its
   * place. Without a barcode, apps from before gifting simply do not list the ticket.
   */
  async hideGifted<T extends { reference: string; order: unknown }>(userId: string, bookings: T[]): Promise<T[]> {
    if (bookings.length === 0) return bookings;
    const gifts = await this.prisma.ticketGift.findMany({
      where: { orderReference: { in: bookings.map((b) => b.reference) }, revokedAt: null },
      include: { toUser: { select: { name: true } } },
    });
    const given = new Map(gifts.filter((g) => g.toUserId !== userId).map((g) => [`${g.orderReference}|${g.barcode}`, g]));
    if (given.size === 0) return bookings;
    return bookings.map((b) => {
      const order = b.order as { lines?: { tickets?: Record<string, unknown>[] }[] } | null;
      if (!order?.lines) return b;
      const lines = order.lines.map((line) => ({
        ...line,
        tickets: (line.tickets ?? []).map((t) => {
          const g = given.get(`${b.reference}|${String(t.barcode)}`);
          if (!g) return t;
          const giver = g.fromUserId === userId;
          return { ...t, barcode: null, qr: null, gift: { id: giver ? g.id : null, to: giver ? g.toUser?.name || g.toEmail : null, claimed: !!g.claimedAt } };
        }),
      }));
      return { ...b, order: { ...order, lines } };
    });
  }

  /** The tickets gifted to this guest, each as a booking holding only that ticket: nothing else of the giver's order. */
  private async received(userId: string, alreadyMine: Set<string>): Promise<Booking[]> {
    const gifts = await this.prisma.ticketGift.findMany({
      where: { toUserId: userId, revokedAt: null },
      include: { fromUser: { select: { name: true } } },
      orderBy: { claimedAt: 'desc' },
    });
    if (gifts.length === 0) return [];
    const seasonEndedAt = await this.directory.seasonEndedAt();
    const out: Booking[] = [];
    for (const g of gifts) {
      if (alreadyMine.has(g.orderReference)) continue;
      // a giver who no longer holds the booking has nothing to give
      const held = await this.prisma.smeetzLinkedOrder.findFirst({ where: { userId: g.fromUserId, orderReference: g.orderReference, source: 'email' } });
      if (!held) continue;
      const line = await this.ticketLine(g.orderReference, g.barcode);
      if (!line || GONE.test(line.itemStatus ?? '') || GONE.test(line.order.status)) continue;
      const order = toGuestOrder({ ...line.order, lines: [line] }, { seasonEndedAt });
      // never the booking reference: whoever holds one can add the whole booking to their own account
      const shown = `gift-${g.id}`;
      out.push({ reference: shown, source: 'gift', linkedAt: g.claimedAt, order: { ...order, reference: shown, valueTotal: 0 }, gift: { from: plain(g.fromUser.name ?? '') || 'a friend' } });
    }
    return out;
  }

  private ticketLine(reference: string, barcode: string) {
    return this.prisma.smeetzOrderLine.findFirst({ where: { barcode, kind: 'TICKET', order: { reference } }, include: { order: true } });
  }

  private async whyNot(line: NonNullable<Awaited<ReturnType<TicketGiftService['ticketLine']>>>): Promise<string | null> {
    if (GONE.test(line.itemStatus ?? '') || GONE.test(line.order.status)) return 'That ticket has been cancelled.';
    if (USED.test(line.itemStatus ?? '')) return 'That ticket has already been used.';
    if (line.showDate) return line.showDate.toISOString().slice(0, 10) < parkDay(new Date()) ? 'That ticket’s day has passed.' : null;
    const ended = await this.directory.seasonEndedAt();
    return ended && line.order.smeetzCreatedAt.getTime() < ended.getTime() ? 'That ticket’s day has passed.' : null;
  }

  private async tell(userId: string, title: string, body: string) {
    await this.push.sendToUsers([userId], title, body, { type: 'ticket', deepLink: '/tickets' }).catch((e) => this.logger.warn(`Gift notice not pushed: ${(e as Error).message}`));
  }

  private tooMany(message: string): never {
    throw new HttpException(message, HttpStatus.TOO_MANY_REQUESTS);
  }
}
