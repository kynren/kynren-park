import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';

/**
 * Scanning a ticket against a real Postgres: it adds the booking only for the address that bought it.
 *
 * Skipped unless MIRROR_TEST_DATABASE_URL points at a DISPOSABLE database with the migrations applied (see
 * smeetz-mirror.db.test.ts). Nothing here can reach Smeetz or send mail.
 */
const url = process.env.MIRROR_TEST_DATABASE_URL ?? '';
const skip = url ? false : 'no MIRROR_TEST_DATABASE_URL (needs a disposable database)';

let prisma: any;
let scanner: any;
let ids: { booker: string; other: string; fresh: string };
let max = 0;
const run = Date.now().toString(36);
const REF = `SCAN${run}`.slice(0, 16);
const THEIRS = `THRS${run}`.slice(0, 16);
const email = (who: string) => `${who}-${run}@example.org`;
const code = (n: string) => `${n}${run}`;

before(async () => {
  if (skip) return;
  process.env.DATABASE_URL = url;
  const { PrismaService } = await import('../dist/prisma/prisma.service.js');
  const { SmeetzEmailLinkService, MAX_SCANS_PER_USER_PER_HOUR } = await import('../dist/smeetz/smeetz-email-link.service.js');
  const { SmeetzOrderDirectory } = await import('../dist/smeetz/order-directory.service.js');
  max = MAX_SCANS_PER_USER_PER_HOUR;
  prisma = new PrismaService();
  await prisma.$connect();
  const smeetz = { get: async () => ({ ok: false }) };
  const directory = new SmeetzOrderDirectory(prisma, smeetz as any);
  scanner = new SmeetzEmailLinkService(prisma, { send: async () => ({ sent: true }) } as any, directory, {} as any);

  const make = async (who: string) => (await prisma.user.create({ data: { email: email(who), name: who } })).id;
  ids = { booker: await make('booker'), other: await make('other'), fresh: await make('fresh') };
  const order = async (id: string, reference: string, buyer: string, tickets: [string, string][]) => {
    await prisma.smeetzOrder.create({
      data: {
        id, reference, status: 'COMPLETED', currency: 'GBP', smeetzCreatedAt: new Date(), smeetzUpdatedAt: new Date(),
        lines: { create: tickets.map(([barcode, qrCode]) => ({ kind: 'TICKET', itemName: 'Day Ticket', priceName: 'Adult', priceValue: 30, barcode, qrCode, itemStatus: 'VALID' })) },
      },
    });
    await prisma.smeetzBuyer.create({ data: { orderId: id, email: buyer, readAt: new Date() } });
  };
  await order(`scan-${run}`, REF, email('booker'), [[code('A'), code('qr-a')], [code('B'), code('qr-b')]]);
  await order(`scan2-${run}`, THEIRS, email('other'), [[code('C'), code('qr-c')]]);
  for (const who of ['booker', 'other'] as const) {
    await prisma.emailVerification.create({ data: { userId: ids[who], email: email(who), codeHash: 'x', expiresAt: new Date(), consumedAt: new Date() } });
  }
});

after(async () => {
  if (skip) return;
  await prisma.user.deleteMany({ where: { id: { in: Object.values(ids) } } });
  await prisma.smeetzBuyer.deleteMany({ where: { orderId: { in: [`scan-${run}`, `scan2-${run}`] } } });
  await prisma.smeetzOrder.deleteMany({ where: { reference: { in: [REF, THEIRS] } } });
  await prisma.$disconnect();
});

const linked = async (userId: string) => (await prisma.smeetzLinkedOrder.findMany({ where: { userId } })).map((l: any) => [l.orderReference, l.source]);
const reason = async (userId: string, scanned: string) => scanner.addByScan(userId, scanned).then(() => 'added', (e: any) => e.message);

test('a ticket of your own booking, by barcode, QR code or reference, adds the booking once', { skip }, async () => {
  assert.deepEqual(await scanner.addByScan(ids.booker, ` ${code('B')} `), { added: true });
  assert.deepEqual(await linked(ids.booker), [[REF, 'email']]);
  assert.deepEqual(await scanner.addByScan(ids.booker, code('qr-a')), { added: false });
  assert.deepEqual(await scanner.addByScan(ids.booker, REF.toLowerCase()), { added: false });
});

test('somebody else’s ticket and a made-up number get the very same answer, and nothing is added', { skip }, async () => {
  const theirs = await reason(ids.booker, code('C'));
  assert.match(theirs, /isn’t in a booking made with your email/);
  assert.equal(await reason(ids.booker, '0000000000'), theirs);
  assert.equal(await reason(ids.booker, THEIRS), theirs);
  assert.deepEqual(await linked(ids.booker), [[REF, 'email']]);
});

test('an account with no proved address is asked to confirm one first', { skip }, async () => {
  assert.match(await reason(ids.fresh, code('A')), /Confirm the email you bought with first/);
  assert.deepEqual(await linked(ids.fresh), []);
});

test('scanning is limited by the hour', { skip }, async () => {
  for (let i = 0; i < max; i++) await reason(ids.other, `${1_000_000_000 + i}`);
  assert.match(await reason(ids.other, code('C')), /Too many tries/);
});
