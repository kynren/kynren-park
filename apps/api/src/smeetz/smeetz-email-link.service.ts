import { BadRequestException, HttpException, HttpStatus, Injectable, Logger, ServiceUnavailableException } from '@nestjs/common';
import { createHmac, randomInt, randomUUID, timingSafeEqual } from 'node:crypto';
import { Prisma } from '@kynren/db';
import { PrismaService } from '../prisma/prisma.service.js';
import { MailService } from '../mail/mail.service.js';
import { SmeetzOrderDirectory } from './order-directory.service.js';
import { TicketGiftService } from './ticket-gifts.service.js';
import { normaliseEmail, type GuestBuyer, type GuestOrder } from './order-shape.js';

export { normaliseEmail };

const CODE_TTL_MS = 10 * 60_000;
const RESEND_COOLDOWN_MS = 60_000;
const MAX_ATTEMPTS_PER_CODE = 5;
const MAX_REQUESTS_PER_USER_PER_HOUR = 5;
const MAX_CODES_PER_EMAIL_PER_HOUR = 3;
const MAX_FAILED_GUESSES_PER_EMAIL_PER_DAY = 15;
const MAX_EMAILS_PER_USER = 3;
export const MAX_SCANS_PER_USER_PER_HOUR = 20;
const NOT_YOURS = 'That ticket isn’t in a booking made with your email. If you bought it with another email, add it below, then scan again.';
const NOT_FOUND = 'We can’t find a booking for that. Check it, or type the booking reference or ticket number instead.';
const NO_BOOKER = 'That booking has no email address we can send a code to. Please ask at Visitor Services.';
const TOO_MANY_CODES = 'Too many codes have been sent. Try again later.';
const HOUR_MS = 60 * 60_000;
const DAY_MS = 24 * HOUR_MS;

function codeSecret(): string {
  return process.env.EMAIL_CODE_SECRET || process.env.JWT_REFRESH_SECRET || '';
}

export function hashCode(verificationId: string, code: string): string {
  return createHmac('sha256', codeSecret()).update(`${verificationId}:${code}`).digest('hex');
}

function sameHash(a: string, b: string): boolean {
  const x = Buffer.from(a, 'hex');
  const y = Buffer.from(b, 'hex');
  return x.length === y.length && timingSafeEqual(x, y);
}

function codeEmail(code: string): string {
  return `
    <div style="font-family:system-ui,Segoe UI,Arial,sans-serif;max-width:520px;margin:0 auto;color:#22314a">
      <h2 style="color:#8f1d21">Kynren — The Storied Lands</h2>
      <p>Use this code in the Kynren app to add your bookings and tickets to your account:</p>
      <p style="font-size:32px;font-weight:800;letter-spacing:6px;margin:16px 0">${code}</p>
      <p style="color:#8a94a6;font-size:13px">The code works for 10 minutes. If you didn't ask for it, you can ignore this email — nothing has been shared.</p>
    </div>`;
}

/** "sam@gmail.com" as "s•••@g•••.com": enough to know whom to ask, without telling a stranger the address. */
export function maskEmail(email: string): string {
  const [local = '', domain = ''] = email.split('@');
  const dot = domain.lastIndexOf('.');
  return `${local.slice(0, 1)}•••@${domain.slice(0, 1)}•••${dot > 0 ? domain.slice(dot) : ''}`;
}

const escapeHtml = (s: string) => s.replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]!);

/** To the person who booked, when somebody else is adding that booking. Their name is letters only: no links ride on it. */
function shareEmail(code: string, reference: string, asker: { name: string | null; email: string | null } | null): string {
  const name = (asker?.name ?? '').replace(/[^\p{L}\p{M} '’-]/gu, '').trim().slice(0, 40);
  const who = [name, asker?.email ? `(${asker.email.slice(0, 120)})` : ''].filter(Boolean).join(' ') || 'Someone';
  return `
    <div style="font-family:system-ui,Segoe UI,Arial,sans-serif;max-width:520px;margin:0 auto;color:#22314a">
      <h2 style="color:#8f1d21">Kynren — The Storied Lands</h2>
      <p><b>${escapeHtml(who)}</b> wants to add your booking <b>${escapeHtml(reference)}</b> to their Kynren app. They will be able to see and show its tickets.</p>
      <p>If that is what you want, give them this code:</p>
      <p style="font-size:32px;font-weight:800;letter-spacing:6px;margin:16px 0">${code}</p>
      <p style="color:#8a94a6;font-size:13px">The code works for 10 minutes. If you don't know them, don't share it and ignore this email — nothing has been shared.</p>
    </div>`;
}

export type ScanAnswer = { added: boolean; confirm?: { request: string; sentTo: string; own: boolean } };

/**
 * Pulls the orders bought with an email address into a guest's account, once they prove they own the address.
 *
 * Two things are kept deliberately blind: the request for a code always answers the same way (so nobody can use it to
 * learn which addresses have bookings), and a code is only ever emailed to an address that has some, or a gifted ticket
 * waiting for it.
 */
@Injectable()
export class SmeetzEmailLinkService {
  private readonly logger = new Logger(SmeetzEmailLinkService.name);

  constructor(
    private readonly prisma: PrismaService,
    private readonly mail: MailService,
    private readonly groups: SmeetzOrderDirectory,
    private readonly gifts: TicketGiftService,
  ) {}

  /** When each guest last scanned, kept in memory: there is one API instance, and a restart forgiving a count costs nothing. */
  private readonly scans = new Map<string, number[]>();

  private tooMany(message: string): never {
    throw new HttpException(message, HttpStatus.TOO_MANY_REQUESTS);
  }

  /** Always resolves the same way, whatever was or was not found; the work after the limit check runs in the background. */
  async requestCode(userId: string, rawEmail: string): Promise<void> {
    const email = normaliseEmail(rawEmail);
    if (!email) throw new BadRequestException('Enter a valid email address');

    const hourAgo = new Date(Date.now() - HOUR_MS);
    const mine = await this.prisma.emailVerification.count({ where: { userId, createdAt: { gt: hourAgo } } });
    if (mine >= MAX_REQUESTS_PER_USER_PER_HOUR) this.tooMany('Too many requests. Try again later.');

    void this.deliver(userId, email).catch((e) => this.logger.error(`Code delivery failed: ${(e as Error).message}`));
  }

  private async deliver(userId: string, email: string): Promise<void> {
    const now = Date.now();

    const verified = await this.verifiedEmails(userId);
    if (!verified.includes(email) && verified.length >= MAX_EMAILS_PER_USER) return;

    const [recentForEmail, recentForPair, failed] = await Promise.all([
      this.prisma.emailVerification.count({ where: { email, createdAt: { gt: new Date(now - HOUR_MS) } } }),
      this.prisma.emailVerification.count({ where: { userId, email, createdAt: { gt: new Date(now - RESEND_COOLDOWN_MS) } } }),
      this.prisma.emailVerification.aggregate({ where: { email, createdAt: { gt: new Date(now - DAY_MS) } }, _sum: { attempts: true } }),
    ]);
    if (recentForEmail >= MAX_CODES_PER_EMAIL_PER_HOUR || recentForPair > 0) return;
    if ((failed._sum.attempts ?? 0) >= MAX_FAILED_GUESSES_PER_EMAIL_PER_DAY) return;

    const orders = await this.groups.ordersForEmail(email);
    if (orders.length === 0 && (await this.gifts.pendingFor(email)) === 0) return;

    const code = String(randomInt(0, 1_000_000)).padStart(6, '0');
    const id = randomUUID();
    await this.prisma.emailVerification.create({
      data: { id, userId, email, codeHash: hashCode(id, code), expiresAt: new Date(now + CODE_TTL_MS) },
    });

    const { sent } = await this.mail.send(email, `Your Kynren code: ${code}`, codeEmail(code));
    if (!sent) this.logger.warn(`A verification code could not be emailed (id ${id}).`);
  }

  async verify(userId: string, rawEmail: string, rawCode: string): Promise<{ linked: number; gifts: number; orders: GuestOrder[] }> {
    const email = normaliseEmail(rawEmail);
    const code = String(rawCode ?? '').replace(/\s+/g, '');
    if (!email || !/^\d{6}$/.test(code)) throw new BadRequestException('Enter the 6-digit code from the email');

    const failed = await this.prisma.emailVerification.aggregate({
      where: { email, createdAt: { gt: new Date(Date.now() - DAY_MS) } },
      _sum: { attempts: true },
    });
    if ((failed._sum.attempts ?? 0) >= MAX_FAILED_GUESSES_PER_EMAIL_PER_DAY) this.tooMany('Too many attempts. Try again tomorrow.');

    const row = await this.prisma.emailVerification.findFirst({
      where: { userId, email, orderReference: null, consumedAt: null, expiresAt: { gt: new Date() } },
      orderBy: { createdAt: 'desc' },
    });
    if (!row || row.attempts >= MAX_ATTEMPTS_PER_CODE) throw new BadRequestException('That code has expired. Request a new one.');

    // Counted before it is compared, so parallel guesses cannot beat the limit.
    await this.prisma.emailVerification.update({ where: { id: row.id }, data: { attempts: { increment: 1 } } });
    if (!sameHash(hashCode(row.id, code), row.codeHash)) throw new BadRequestException('That code is not right.');

    let orders: GuestOrder[];
    try {
      orders = await this.groups.ordersForEmail(email);
    } catch (e) {
      // The code was right: give the attempt back, so a lookup outage does not cost the guest their code.
      await this.prisma.emailVerification.update({ where: { id: row.id }, data: { attempts: { decrement: 1 } } });
      throw e;
    }

    await this.prisma.emailVerification.update({ where: { id: row.id }, data: { consumedAt: new Date() } });
    await this.store(userId, email, orders);
    const gifts = await this.gifts.claim(userId, email);
    return { linked: orders.length, gifts, orders };
  }

  /** Looks again, for every address this guest has proved they own: bookings made since are picked up. */
  async refresh(userId: string): Promise<{ linked: number }> {
    const emails = await this.verifiedEmails(userId);
    let linked = 0;
    let failures = 0;
    for (const email of emails) {
      try {
        const orders = await this.groups.ordersForEmail(email);
        await this.store(userId, email, orders);
        linked += orders.length;
      } catch {
        failures += 1;
      }
    }
    // bookings shared with them by whoever booked are looked at again too, so a cancelled ticket does not linger
    for (const link of await this.prisma.smeetzLinkedOrder.findMany({ where: { userId, source: 'shared' } })) {
      const order = await this.groups.guestOrder(link.orderReference).catch(() => null);
      if (!order) continue;
      await this.prisma.smeetzLinkedOrder.update({ where: { id: link.id }, data: { snapshot: order as unknown as Prisma.InputJsonValue, snapshotAt: new Date() } });
    }
    if (emails.length > 0 && failures === emails.length) throw new HttpException('Booking lookup is temporarily unavailable', HttpStatus.SERVICE_UNAVAILABLE);
    return { linked };
  }

  /**
   * The name, phone and address the booking system holds for this guest, from the addresses they have proved they own - and
   * nothing for an address they have not. A lookup that is down just means nothing to show yet.
   */
  async profile(userId: string): Promise<GuestBuyer> {
    const out: GuestBuyer = { name: null, phone: null, address: null };
    for (const email of await this.verifiedEmails(userId)) {
      try {
        // The address is not in the index until a guest asks for their own details: read it then, once.
        await this.groups.fillAddress(email);
        const { buyer } = await this.groups.lookup(email);
        out.name ??= buyer?.name ?? null;
        out.phone ??= buyer?.phone ?? null;
        out.address ??= buyer?.address ?? null;
      } catch {
        // try the next address
      }
    }
    return out;
  }

  /**
   * Scan a ticket, or type its number or booking reference. One bought with an address this guest has proved is added at
   * once. Anybody else's booking needs a code, emailed to whoever booked it ([offer] false: no code is sent, for apps too
   * old to take one). Tries are limited, so numbers cannot be guessed at.
   */
  async addByScan(userId: string, rawCode: unknown, { offer = true }: { offer?: boolean } = {}): Promise<ScanAnswer> {
    const code = typeof rawCode === 'string' ? rawCode.trim() : '';
    if (!code || code.length > 500) throw new BadRequestException('That code couldn’t be read. Try again.');

    const now = Date.now();
    const recent = (this.scans.get(userId) ?? []).filter((at) => now - at < HOUR_MS);
    if (recent.length >= MAX_SCANS_PER_USER_PER_HOUR) this.tooMany('Too many tries. Try again in an hour.');
    this.scans.set(userId, [...recent, now]);

    // a ticket gifted to them is theirs already
    if (await this.prisma.ticketGift.findFirst({ where: { toUserId: userId, barcode: code, revokedAt: null } })) return { added: false };

    for (const email of await this.verifiedEmails(userId)) {
      const orders = await this.groups.ordersForEmail(email);
      const order = orders.find((o) => o.reference.toLowerCase() === code.toLowerCase() || o.lines.some((l) => l.tickets.some((t) => t.barcode === code || t.qr === code)));
      if (!order) continue;
      const had = await this.prisma.smeetzLinkedOrder.findUnique({ where: { userId_orderReference: { userId, orderReference: order.reference } } });
      await this.store(userId, email, [order]);
      return { added: !had };
    }

    if (!offer) throw new BadRequestException(NOT_YOURS);
    const found = await this.groups.findByCode(code);
    if (!found) throw new BadRequestException(NOT_FOUND);
    if (await this.prisma.smeetzLinkedOrder.findUnique({ where: { userId_orderReference: { userId, orderReference: found.reference } } })) return { added: false };
    return { added: false, confirm: await this.sendShareCode(userId, found) };
  }

  private async sendShareCode(userId: string, order: { id: string; reference: string }): Promise<NonNullable<ScanAnswer['confirm']>> {
    const email = await this.groups.buyerEmail(order.id);
    if (!email) throw new BadRequestException(NO_BOOKER);
    const me = await this.prisma.user.findUnique({ where: { id: userId }, select: { email: true, name: true } });
    const own = normaliseEmail(me?.email) === email;
    const now = Date.now();
    const answer = (request: string) => ({ request, sentTo: maskEmail(email), own });

    // a code just sent still stands: a camera held on a ticket must not send a stream of emails
    const fresh = await this.prisma.emailVerification.findFirst({
      where: { userId, email, orderReference: order.reference, consumedAt: null, createdAt: { gt: new Date(now - RESEND_COOLDOWN_MS) } },
      orderBy: { createdAt: 'desc' },
    });
    if (fresh) return answer(fresh.id);

    const [mine, toThem, failed] = await Promise.all([
      this.prisma.emailVerification.count({ where: { userId, createdAt: { gt: new Date(now - HOUR_MS) } } }),
      this.prisma.emailVerification.count({ where: { email, createdAt: { gt: new Date(now - HOUR_MS) } } }),
      this.prisma.emailVerification.aggregate({ where: { email, createdAt: { gt: new Date(now - DAY_MS) } }, _sum: { attempts: true } }),
    ]);
    if (mine >= MAX_REQUESTS_PER_USER_PER_HOUR || toThem >= MAX_CODES_PER_EMAIL_PER_HOUR || (failed._sum.attempts ?? 0) >= MAX_FAILED_GUESSES_PER_EMAIL_PER_DAY) this.tooMany(TOO_MANY_CODES);

    const code = String(randomInt(0, 1_000_000)).padStart(6, '0');
    const id = randomUUID();
    await this.prisma.emailVerification.create({
      data: { id, userId, email, orderReference: order.reference, codeHash: hashCode(id, code), expiresAt: new Date(now + CODE_TTL_MS) },
    });
    const { sent } = await this.mail.send(email, own ? `Your Kynren code: ${code}` : 'Someone wants to add your Kynren booking', own ? codeEmail(code) : shareEmail(code, order.reference, me));
    if (!sent) {
      await this.prisma.emailVerification.delete({ where: { id } });
      throw new ServiceUnavailableException('We couldn’t send the email just now. Try again in a few minutes.');
    }
    return answer(id);
  }

  /** The code from the booker's email adds that booking, and only that one. */
  async confirmShare(userId: string, rawRequest: unknown, rawCode: unknown): Promise<{ added: boolean }> {
    const code = String(rawCode ?? '').replace(/\s+/g, '');
    if (!/^\d{6}$/.test(code)) throw new BadRequestException('Enter the 6-digit code from the email');
    const row = await this.prisma.emailVerification.findFirst({
      where: { id: String(rawRequest ?? ''), userId, orderReference: { not: null }, consumedAt: null, expiresAt: { gt: new Date() } },
    });
    if (!row || !row.orderReference || row.attempts >= MAX_ATTEMPTS_PER_CODE) throw new BadRequestException('That code has expired. Request a new one.');
    const failed = await this.prisma.emailVerification.aggregate({ where: { email: row.email, createdAt: { gt: new Date(Date.now() - DAY_MS) } }, _sum: { attempts: true } });
    if ((failed._sum.attempts ?? 0) >= MAX_FAILED_GUESSES_PER_EMAIL_PER_DAY) this.tooMany('Too many attempts. Try again tomorrow.');

    // Counted before it is compared, so parallel guesses cannot beat the limit.
    await this.prisma.emailVerification.update({ where: { id: row.id }, data: { attempts: { increment: 1 } } });
    if (!sameHash(hashCode(row.id, code), row.codeHash)) throw new BadRequestException('That code is not right.');

    const me = await this.prisma.user.findUnique({ where: { id: userId }, select: { email: true } });
    if (normaliseEmail(me?.email) === row.email) {
      // it went to their own address, so it proves that too, just as "Find my bookings" would
      const orders = await this.groups.ordersForEmail(row.email);
      await this.prisma.emailVerification.update({ where: { id: row.id }, data: { consumedAt: new Date(), orderReference: null } });
      await this.store(userId, row.email, orders);
      await this.gifts.claim(userId, row.email);
      return { added: true };
    }

    const order = await this.groups.guestOrder(row.orderReference);
    if (!order) throw new BadRequestException(NOT_FOUND);
    await this.prisma.emailVerification.update({ where: { id: row.id }, data: { consumedAt: new Date() } });
    const snapshot = order as unknown as Prisma.InputJsonValue;
    // the booker's address is not kept on this guest's record
    await this.prisma.smeetzLinkedOrder.upsert({
      where: { userId_orderReference: { userId, orderReference: order.reference } },
      create: { userId, orderReference: order.reference, source: 'shared', snapshot, snapshotAt: new Date() },
      update: {},
    });
    return { added: true };
  }

  async verifiedEmails(userId: string): Promise<string[]> {
    const rows = await this.prisma.emailVerification.findMany({
      where: { userId, consumedAt: { not: null }, orderReference: null },
      select: { email: true },
      distinct: ['email'],
    });
    return rows.map((r) => r.email);
  }

  private async store(userId: string, email: string, orders: GuestOrder[]): Promise<void> {
    const now = new Date();
    for (const order of orders) {
      const snapshot = order as unknown as Prisma.InputJsonValue;
      await this.prisma.smeetzLinkedOrder.upsert({
        where: { userId_orderReference: { userId, orderReference: order.reference } },
        create: { userId, orderReference: order.reference, source: 'email', email, snapshot, snapshotAt: now },
        // proving the address outranks having had the booking shared: its tickets are then theirs to gift
        update: { snapshot, snapshotAt: now, source: 'email', email },
      });
    }
  }
}
